import {
  ANSWER_TIMEOUT_MS,
  SIGN_IN_PATH,
  reasonOf,
  reportUnsaved,
} from "utils/connection_errors";
import { closeWindow, fold } from "utils/motion";

// Changes shown before the server answers. They are sent past Turbo: its answer to a form is a new
// page, which would close whatever was opened meanwhile. The page is refreshed once, when no save is
// on its way and nothing is open over it. The server's side is the InstantSaves concern.
//
// A button or a link with data-instant-save="deleted" or "paid" works this way when the row it is
// about, data-instant-row, is on the page. Without the row it is left to Turbo.

const REFRESH_CHECK_MS = 300;

let onTheirWay = 0;
let refreshTimer = null;
let visiting = false;
let asked = false;
let refreshing = false;
let stale = false;

// The page that arrived was not put on the screen, so it still shows the old one.
export const isStale = () => stale;

// Resolves to { ok: true } or { reason, message, html, status }.
export async function send(url, body, headers = {}) {
  onTheirWay += 1;
  try {
    const token = document.querySelector('meta[name="csrf-token"]')?.content;
    const response = await fetch(url, {
      method: "POST",
      body: new URLSearchParams(body),
      // Goes on when the app is closed right after the tap.
      keepalive: true,
      signal: AbortSignal.timeout(ANSWER_TIMEOUT_MS),
      headers: {
        Accept: "text/vnd.turbo-stream.html, text/html, application/xhtml+xml",
        "X-Instant-Save": "1",
        ...(token && { "X-CSRF-Token": token }),
        ...headers,
      },
    });
    if (response.status === 204) return { ok: true };

    if (
      response.redirected &&
      new URL(response.url).pathname === SIGN_IN_PATH
    ) {
      return { reason: "signedOut" };
    }
    if (response.status === 422) {
      const text = await response.text();
      const plain = response.headers
        .get("Content-Type")
        ?.startsWith("text/plain");
      return plain
        ? { reason: "refused", message: text }
        : { reason: "invalid", html: text };
    }
    return { reason: "serverError", status: response.status };
  } catch (error) {
    return { reason: await reasonOf(error) };
  } finally {
    onTheirWay -= 1;
  }
}

document.addEventListener("turbo:visit", () => {
  visiting = true;
  refreshing = asked;
  asked = false;
});
document.addEventListener("turbo:load", () => {
  visiting = false;
  if (stale) refreshWhenIdle();
});

// A window opened while the page was on its way would be closed by it.
document.addEventListener("turbo:before-render", ({ detail }) => {
  stale = refreshing && inUse();
  if (stale) detail.render = () => {};
});

function inUse() {
  return (
    document.querySelector(
      'dialog[open], [data-ds--popover-target="content"]:not(.hidden), [aria-grabbed="true"]',
    ) !== null ||
    document.activeElement?.matches(
      'input:not([type="checkbox"]), textarea, select, [contenteditable]',
    )
  );
}

export function refreshPage() {
  // Turbo's copies of pages, shown on the way back, do not have the change.
  window.Turbo.cache.clear();
  refreshWhenIdle();
}

function refreshWhenIdle() {
  clearTimeout(refreshTimer);
  // Without a connection Turbo would leave the page for the browser's own message.
  if (onTheirWay > 0 || visiting || !navigator.onLine || inUse()) {
    refreshTimer = setTimeout(refreshWhenIdle, REFRESH_CHECK_MS);
  } else {
    asked = true;
    window.Turbo.visit(window.location.href, { action: "replace" });
  }
}

const GROUP = '[id^="entry-group-"]';

const effects = {
  deleted: {
    async apply(row) {
      const group = row.closest(GROUP);
      const shown = group?.querySelectorAll(
        'turbo-frame[id^="entry_"]:not([hidden])',
      );
      const leaving = shown?.length === 1 ? group : row;
      // A frame is an inline box, without a height of its own.
      await fold(leaving === row ? row.querySelector("div") : group);
      leaving.hidden = true;
    },
    undo(row) {
      row.hidden = false;
      const group = row.closest(GROUP);
      if (group) group.hidden = false;
    },
  },
  paid: {
    apply: (row) => row.setAttribute("data-paid", ""),
    undo: (row) => row.removeAttribute("data-paid"),
  },
};

document.addEventListener(
  "click",
  async (event) => {
    const control = event.target.closest?.("[data-instant-save]");
    if (!control || event.ctrlKey || event.metaKey || event.shiftKey) return;

    const { instantSave, instantRow, turboConfirm } = control.dataset;
    // Looked for anew each time: the page may have been refreshed in between.
    const row = () => document.getElementById(instantRow);
    if (!row()) return;

    event.preventDefault();
    event.stopImmediatePropagation();
    if (
      turboConfirm &&
      !(await window.Turbo.config.forms.confirm(turboConfirm))
    ) {
      return;
    }

    const url = control.form?.action ?? control.href;
    const body = control.form ? [...new FormData(control.form)] : [];
    const { apply, undo } = effects[instantSave];

    const closing = closeWindow(control.closest("dialog"));
    const save = {
      async retry() {
        const applied = row() && apply(row());
        const result = await send(url, body);
        // A window still sliding away would take the message with it.
        await Promise.all([applied, closing]);
        // Gone already: the change was made, but its answer got lost.
        const done =
          result.ok || (instantSave === "deleted" && result.status === 404);
        if (done) {
          refreshPage();
        } else {
          if (row()) undo(row());
          reportUnsaved(save, result.reason, result.message);
        }
        return done;
      },
    };

    save.retry();
  },
  { capture: true },
);
