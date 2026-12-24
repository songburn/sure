// Says so when a save or a tap never reached the server, or it broke down.
// Turbo writes both to the console only: an edit looked saved when it was not,
// and an error page took the place of a form with everything typed into it.
//
// The toast is rendered by the server into a template
// (layouts/shared/_connection_error.html.erb), so its texts are translated.
// Page visits are left alone: Turbo reloads the page, which shows what is wrong.

const TAP_TO_REQUEST_MS = 1000;
export const SIGN_IN_PATH = "/sessions/new";
const PROBE_TIMEOUT_MS = 3000;
export const ANSWER_TIMEOUT_MS = 15000;
// Turbo waits for ever. Only quick requests get a limit: an import may take longer.
const QUICK =
  'turbo-frame#drawer, #drawer form[data-controller~="auto-submit-form"], turbo-frame#category_dropdown form';

let lastClick = Number.NEGATIVE_INFINITY;
const submitters = new WeakMap();
const tappedFrames = new WeakSet();

// What the server has not taken yet, with the reason: forms, frames, and saves sent without Turbo
// (instant_saves.js), which are objects that can `retry`. The fields of an operation are forms of
// their own: saving one leaves the others unsaved.
const failed = new Map();
let retrying = null;

const isForm = (target) => target instanceof HTMLFormElement;

// Only frames somebody asked for: others load on their own, in the background.
const isTappedFrame = (target) => tappedFrames.has(target);

document.addEventListener(
  "click",
  () => {
    lastClick = performance.now();
  },
  { capture: true },
);

document.addEventListener("turbo:before-fetch-request", (event) => {
  const { target, detail } = event;
  if (target.matches(QUICK) && AbortSignal.any) {
    detail.fetchOptions.signal = AbortSignal.any([
      detail.fetchOptions.signal,
      AbortSignal.timeout(ANSWER_TIMEOUT_MS),
    ]);
  }
  if (target.localName !== "turbo-frame") return;

  if (performance.now() - lastClick < TAP_TO_REQUEST_MS) {
    tappedFrames.add(target);
  } else {
    tappedFrames.delete(target);
  }
});

document.addEventListener("turbo:submit-start", ({ target, detail }) => {
  submitters.set(target, {
    submitter: detail.formSubmission.submitter,
    saves: !detail.formSubmission.isSafe,
    // Turbo makes such a form for a link with a method and removes it afterwards.
    ofLink: target.hidden && target.parentElement === document.body,
  });
});

document.addEventListener(
  "turbo:fetch-request-error",
  async ({ target, detail }) => {
    if (!isForm(target) && !isTappedFrame(target)) return;

    fail(target, await reasonOf(detail.error));
  },
);

export async function reasonOf(error) {
  if (error.name === "TimeoutError") return "timeout";
  return (await signedOut()) ? "signedOut" : "offline";
}

// Handled here, an error leaves the form or the frame as it was.
document.addEventListener("turbo:before-fetch-response", (event) => {
  const { target, detail } = event;
  if (!isForm(target) && !isTappedFrame(target)) return;

  const { statusCode, redirected, location, contentType } =
    detail.fetchResponse;
  const inFrame = target.closest("turbo-frame");

  if (inFrame && redirected && location.pathname === SIGN_IN_PATH) {
    event.preventDefault();
    fail(target, "signedOut");
  } else if (
    statusCode >= 500 &&
    !contentType?.startsWith("text/vnd.turbo-stream.html")
  ) {
    event.preventDefault();
    fail(target, "serverError");
  } else if (failed.delete(target) && target !== retrying) {
    showFailed();
  }
});

// One at a time: Turbo drops a save still on its way when the same frame sends another.
document.addEventListener("turbo:submit-end", ({ target, detail }) => {
  if (target !== retrying) return;

  retrying = null;
  if (submitters.get(target)?.ofLink) target.remove();
  if (detail.success) setTimeout(retryNext);
});

async function retryNext() {
  const [next] = unsaved();
  if (!next) return showFailed();

  if (!isForm(next)) {
    failed.delete(next);
    if (await next.retry()) retryNext();
    return;
  }

  retrying = next;
  const { submitter } = submitters.get(next);
  if (!next.isConnected) document.body.append(next);
  next.requestSubmit(submitter?.isConnected ? submitter : null);
}

function unsaved() {
  for (const target of failed.keys()) {
    const gone = target instanceof Element && !target.isConnected;
    if (gone && !submitters.get(target)?.ofLink) failed.delete(target);
  }
  return [...failed.keys()].filter((target) => target.retry || isForm(target));
}

// `message` is what the server itself has to say about it.
export function reportUnsaved(save, reason, message) {
  save.message = message;
  fail(save, reason);
}

export function forgetUnsaved(save) {
  if (failed.delete(save)) showFailed();
}

function fail(target, reason) {
  failed.delete(target);
  failed.set(target, reason);
  retrying = null;
  showFailed();
}

// Cloudflare Access answers a request without a valid session with a redirect to
// its login page on another domain. To fetch that looks just like no connection,
// so ask again without following it. The header makes Access answer 401 instead.
async function signedOut() {
  try {
    const response = await fetch("/up", {
      cache: "no-store",
      redirect: "manual",
      signal: AbortSignal.timeout(PROBE_TIMEOUT_MS),
      headers: { "X-Requested-With": "XMLHttpRequest" },
    });
    return response.type === "opaqueredirect" || response.status === 401;
  } catch {
    return false;
  }
}

function hide() {
  document.getElementById("connection-error-toast")?.remove();
}

// The latest unsaved change, or else the latest frame that did not open.
function showFailed() {
  hide();
  const target = unsaved().at(-1) ?? [...failed.keys()].at(-1);
  const template = document.getElementById("connection-error");
  if (!target || !template) return;

  const reason = failed.get(target);
  const toast = template.content.firstElementChild.cloneNode(true);
  toast.id = "connection-error-toast";

  const saves = target.retry || submitters.get(target)?.saves;
  const key = `${saves ? "unsaved" : "unopened"}-${reason}`;
  for (const message of toast.querySelectorAll("[data-connection-error]")) {
    message.hidden = message.dataset.connectionError !== key;
  }
  if (reason === "refused") {
    toast.querySelector(`[data-connection-error="${key}"]`).textContent =
      target.message;
  }

  const retry = toast.querySelector("[data-connection-retry]");
  const signIn = toast.querySelector("[data-connection-sign-in]");
  retry.hidden =
    ["signedOut", "refused"].includes(reason) ||
    !(target.retry || isForm(target));
  signIn.hidden = reason !== "signedOut";

  // Gone from the dialog by the time the click gets there, the toast would pass
  // for a click outside, which closes the dialog.
  toast.addEventListener("click", (event) => event.stopPropagation());
  signIn.addEventListener("click", () => window.location.reload());
  // A form in sight still shows what was typed. Of the rest nothing is left on the screen, so the
  // message closed means it is given up, and trying another change again must not bring it along.
  toast
    .querySelector("[data-connection-close]")
    .addEventListener("click", () => {
      for (const change of unsaved()) {
        const inSight = isForm(change) && change.getClientRects().length > 0;
        if (!inSight) failed.delete(change);
      }
    });
  if (reason === "refused") failed.delete(target);
  retry.addEventListener("click", () => {
    hide();
    retryNext();
  });

  host().append(toast);
}

// Everything behind an open dialog is out of reach, so the toast goes into it.
function host() {
  const dialog = [...document.querySelectorAll("dialog:modal")].at(-1);
  return (
    dialog?.querySelector('[data-ds--dialog-target="content"]') ??
    dialog ??
    document.getElementById("notification-tray")
  );
}
