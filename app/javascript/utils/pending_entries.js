import { paintCategoryIcon } from "utils/category_icon";
import { forgetUnsaved, reportUnsaved } from "utils/connection_errors";
import { isStale, refreshPage, send } from "utils/instant_saves";
import { unfold } from "utils/motion";
import { leaveWindow } from "utils/phone_entry_motion";
import { repeatsTitle } from "utils/row_title";

// New operations entered on a phone. The form closes at once and the operation stands in the list,
// pale, until the server has it. Till then it is kept on the phone, so that a lost connection or a
// closed app does not lose it, and it is sent again when the app opens or the connection is back.
// Sent twice, it is recorded once: the form's idempotency key goes with it.
//
// The list of operations carries the templates, phone_entries/_pending.html.erb.

const STORE = "pendingEntries";
const ENTRIES_PATH = "/transactions";
// Another try will not help: the user has to decide.
const FINAL = ["invalid", "refused"];

let user = null;
let entries = [];
// Taken by the server, shown until a page that has them arrives.
let saved = [];
let visitStarted = 0;
let sending = null;
let closing = null;
const reports = new WeakMap();

const findHost = () => document.querySelector("[data-pending-entries]");
const currentUser = () =>
  document.querySelector("[data-app-layout-user-id-value]")?.dataset
    .appLayoutUserIdValue;

function read() {
  try {
    const stored = window.localStorage.getItem(`${STORE}:${user}`);
    return (JSON.parse(stored) ?? []).map((entry) => ({
      ...entry,
      reason: null,
    }));
  } catch {
    return [];
  }
}

function write() {
  try {
    window.localStorage.setItem(`${STORE}:${user}`, JSON.stringify(entries));
  } catch {
    // Storage is blocked or full: they stay in the memory of this page.
  }
}

function drop(entry) {
  entries = entries.filter((other) => other !== entry);
  write();
  if (reports.has(entry)) forgetUnsaved(reports.get(entry));
}

document.addEventListener(
  "submit",
  (event) => {
    const form = event.target;
    const host = findHost();
    if (form.id !== "phone_entry_form" || !host) return;

    const fields = [...new FormData(form)].filter(
      ([name]) => name !== "authenticity_token",
    );
    const value = (name) =>
      fields.find(([field]) => field === `entry${name}`)?.[1];
    const key = value("[idempotency_key]");
    // Without an account the server has something to say, so the form waits for it.
    if (!key || !value("[account_id]")) return;

    event.preventDefault();
    event.stopImmediatePropagation();

    const nature = value("[nature]");
    const category = value("[entryable_attributes][category_id]");
    const categoryName =
      category && findOption(form, category)?.dataset.categoryName;
    entries.push({
      key,
      fields,
      name: value("[name]") || categoryName || host.dataset[nature],
      category,
      categoryName: categoryName || host.dataset.uncategorized,
      nature,
      amount: value("[amount]"),
      currency: value("[currency]"),
      date: value("[date]"),
    });
    write();
    // The new row unfolds before the eyes, not behind the window.
    closing = leaveWindow(form.closest("dialog"), () => unfold(rowOf({ key })));
    sendAll();
    draw();
  },
  { capture: true },
);

// One by one: there may be several after a day without a connection.
async function sendAll(resend = () => false) {
  if (sending || currentUser() !== user) return;

  const tried = new Set();
  const next = () =>
    entries.find(
      (entry) => !tried.has(entry) && (!entry.reason || resend(entry)),
    );
  for (let entry = next(); entry; entry = next()) {
    tried.add(entry);
    sending = entry;
    entry.reason = null;
    draw();
    const result = await send(ENTRIES_PATH, entry.fields, {
      "Turbo-Frame": "modal",
    });
    // An answer quicker than the window slides away would find it still open.
    await closing;
    sending = null;
    // Unless another user has signed in meanwhile.
    if (entries.includes(entry)) settle(entry, result);
    draw();
  }
}

function settle(entry, { ok, reason, message, html }) {
  if (ok) {
    saved.push({ ...entry, at: performance.now() });
    drop(entry);
    refreshPage();
  } else if (reason === "invalid" && openForm(html)) {
    drop(entry);
  } else {
    entry.reason = reason;
    entry.message = message;
    if (!inSight(entry)) report(entry);
  }
}

// The form with the server's remarks, as if it had never been closed.
function openForm(html) {
  if (!findHost() || document.querySelector("dialog[open]")) return false;

  const page = new DOMParser().parseFromString(html, "text/html");
  const dialog = page.querySelector("turbo-frame#modal dialog");
  if (!dialog) return false;

  document.getElementById("modal").replaceChildren(dialog);
  return true;
}

function report(entry) {
  if (!reports.has(entry)) {
    reports.set(entry, {
      async retry() {
        await sendAll((other) => other === entry);
        return !entries.includes(entry);
      },
    });
  }
  const reason = entry.reason === "invalid" ? "serverError" : entry.reason;
  reportUnsaved(reports.get(entry), reason, entry.message);
}

const rowOf = ({ key }) =>
  document.querySelector(`[data-pending-entry="${CSS.escape(key)}"]`);

function inSight(entry) {
  const box = rowOf(entry)?.getBoundingClientRect();
  return Boolean(box) && box.bottom > 0 && box.top < window.innerHeight;
}

const findOption = (root, category) =>
  root.querySelector(
    `[data-category-select-target="option"][data-category-id="${CSS.escape(category)}"]`,
  );

// The page is drawn by the server, so after each change of it these rows are put in again.
function draw() {
  for (const drawn of document.querySelectorAll(
    "[data-pending-entry], [data-pending-tray]",
  )) {
    drawn.remove();
  }
  const host = findHost();
  if (!host) return;

  hideFinished();
  for (const entry of [...saved, ...entries]) {
    try {
      listOf(host, entry.date).prepend(buildRow(host, entry));
    } catch (error) {
      // Sending it matters more than showing it.
      console.error(error);
    }
  }
}

// A payment that waited for its amount has it: the operation above takes its place.
function hideFinished() {
  const finished = [...saved, ...entries].map(
    ({ fields }) => fields.find(([name]) => name === "phone_message_id")?.[1],
  );
  for (const row of document.querySelectorAll("[data-unfinished]")) {
    const filled = finished.includes(row.dataset.unfinished);
    // One that has just been deleted is hidden too, and not from here.
    if (filled || row.hasAttribute("data-filled")) row.hidden = filled;
    row.toggleAttribute("data-filled", filled);
  }
}

const copyOf = (host, name) =>
  host
    .querySelector(`template[data-pending-template="${name}"]`)
    .content.firstElementChild.cloneNode(true);

// The day the operation belongs to, or a day of its own over the list.
function listOf(host, date) {
  const day = document.querySelector(
    `#entry-group-${date} > :last-child, [data-pending-tray="${date}"] > :last-child`,
  );
  if (day) return day;

  const tray = copyOf(host, "tray");
  tray.dataset.pendingTray = date;
  tray.querySelector("[data-pending-day]").textContent = new Date(
    `${date}T12:00`,
  )
    .toLocaleDateString(host.dataset.locale, {
      day: "numeric",
      month: "long",
      year: "numeric",
    })
    .replace(/\s*г\.$/, "");
  document.getElementById("entry-selection-bar").after(tray);
  return tray.lastElementChild;
}

function buildRow(host, entry) {
  const row = copyOf(host, "row");
  const part = (name) => row.querySelector(`[data-pending-${name}]`);
  row.dataset.pendingEntry = entry.key;
  row.dataset.state = entry.at ? "saved" : entry.reason ? "failed" : "saving";
  part("name").textContent = entry.name;
  part("category").textContent = entry.categoryName;
  part("category").hidden = repeatsTitle(entry.name, entry.categoryName);
  part("amount").textContent = format(host, entry);
  if (entry.message) part("message").textContent = entry.message;
  paintIcon(host, part("icon").querySelector("span"), entry.category);

  const signedOut = entry.reason === "signedOut";
  part("retry").hidden = signedOut;
  part("sign-in").hidden = !signedOut;
  part("retry").addEventListener("click", () =>
    sendAll((other) => other === entry),
  );
  part("sign-in").addEventListener("click", () => window.location.reload());
  part("discard").addEventListener("click", async () => {
    if (!(await window.Turbo.config.forms.confirm(host.dataset.discard))) {
      return;
    }
    drop(entry);
    draw();
  });
  return row;
}

function paintIcon(host, place, category) {
  if (!category) return;

  const form = host.querySelector(
    'template[data-phone-entry-launcher-target="template"]',
  ).content;
  const badge = findOption(form, category)?.querySelector(
    "[data-category-select-badge] span[style]",
  );
  if (badge) paintCategoryIcon(place, badge);
}

// As Money#format does, by the settings it gave for the currencies of the accounts.
function format(host, { amount, currency, nature }) {
  const sign = nature === "inflow" ? "" : "-";
  const options = JSON.parse(host.dataset.formats)[currency];
  if (!options) return `${sign}${amount} ${currency}`;

  const [whole, fraction] = Number(amount)
    .toFixed(options.precision)
    .split(".");
  const grouped = whole.replace(/\B(?=(\d{3})+$)/g, () => options.delimiter);
  const number = fraction ? grouped + options.separator + fraction : grouped;
  return (
    sign +
    options.format.replace("%n", () => number).replace("%u", () => options.unit)
  );
}

document.addEventListener("turbo:visit", () => {
  visitStarted = performance.now();
});

document.addEventListener("turbo:render", () => {
  const preview = document.documentElement.hasAttribute("data-turbo-preview");
  if (!preview && !isStale()) {
    saved = saved.filter(({ at }) => at > visitStarted);
  }
  draw();
});

// The list alone was replaced: by another period, or by a refresh.
let listAsked = 0;

document.addEventListener("turbo:before-fetch-request", ({ target }) => {
  if (target.id === "operations") listAsked = performance.now();
});
document.addEventListener("turbo:frame-render", ({ target }) => {
  if (target.id === "operations") listArrived(listAsked);
});
document.addEventListener("operations:refreshed", ({ detail }) =>
  listArrived(detail.startedAt),
);
document.addEventListener("endless-list:extended", () => draw());

function listArrived(startedAt) {
  saved = saved.filter(({ at }) => at > startedAt);
  draw();
}

const resend = () => sendAll(({ reason }) => !FINAL.includes(reason));

document.addEventListener("turbo:load", () => {
  if (currentUser() && currentUser() !== user) {
    user = currentUser();
    saved = [];
    entries = read();
    draw();
  }
  resend();
});
window.addEventListener("online", resend);
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible") resend();
});
