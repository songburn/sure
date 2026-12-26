import { SIGN_IN_PATH } from "utils/connection_errors";

// Opens an operation's window during the tap. The server's window then fills it in place: replaced,
// it would close and open again before the eyes. The template is transactions/_opening.html.erb; a
// phone has its own, phone_entries/_opening.html.erb, with the fields where they are going to be.

const isDrawer = (target) => target.id === "drawer";
const opened = () => document.querySelector("#drawer > dialog[data-opening]");

// Closed before the server answered, so the answer is not to open it again.
let givenUp = false;

document.addEventListener("turbo:before-fetch-request", ({ target }) => {
  if (isDrawer(target)) givenUp = false;
});

function giveUp() {
  const dialog = opened();
  givenUp = true;
  if (dialog?.open) dialog.close();
}

document.addEventListener(
  "turbo:click",
  ({ target: link }) => {
    if (link.dataset.turboFrame !== "drawer") return;

    const template = document.getElementById("opening-window");
    if (!template || !link.dataset.openingDate) return;

    const dialog = template.content.querySelector("dialog").cloneNode(true);
    const row = link.closest('[data-controller~="clickable-row"]');
    const amount = row?.querySelector("[data-row-amount]");
    if (!amount) return;

    const { openingCurrency, openingDate, openingNature } = link.dataset;
    write(dialog, "name", link.textContent.trim());
    write(dialog, "currency", openingCurrency);
    write(dialog, "date", openingDate);
    if (dialog.querySelector("input")) fillFields(dialog, link.dataset);
    else write(dialog, "amount", amount.textContent.trim());
    for (const type of dialog.querySelectorAll("[data-nature]")) {
      type.classList.toggle(
        "segmented-control__segment--active",
        type.dataset.nature === openingNature,
      );
    }
    // With its classes: they hide it in the privacy mode.
    dialog
      .querySelector("[data-opening-amount]")
      .classList.add(
        ...[...amount.classList].filter((name) => name.startsWith("privacy")),
      );

    dialog.addEventListener("close", () => {
      if (dialog.hasAttribute("data-opening")) givenUp = true;
    });
    document.getElementById("drawer").replaceChildren(dialog);
  },
  { capture: true },
);

function write(dialog, name, text) {
  for (const part of dialog.querySelectorAll(`[data-opening-${name}]`)) {
    part[part.matches("input, textarea") ? "value" : "textContent"] = text;
  }
}

// The phone's window has the fields themselves, only to be looked at until the server's come.
function fillFields(dialog, row) {
  for (const part of dialog.querySelectorAll("[data-controller]")) {
    part.removeAttribute("data-controller");
  }
  for (const part of dialog.querySelectorAll(".form-field, details")) {
    part.inert = true;
  }

  write(dialog, "amount", row.openingAmount);
  dialog.querySelector('[data-money-field-target="symbol"]').textContent =
    row.openingSymbol;
  dialog.querySelector('[data-currency-screen-target="button"]').textContent =
    row.openingCurrency;
  for (const tiles of dialog.querySelectorAll("[data-opening-nature]")) {
    tiles.classList.toggle(
      "hidden",
      tiles.dataset.openingNature !== row.openingNature,
    );
  }
  for (const name of row.openingRows?.split(" ") ?? []) {
    dialog
      .querySelector(`[data-opening-row="${name}"]`)
      .classList.remove("hidden");
  }
  if (row.openingNotes) {
    write(dialog, "notes", row.openingNotes);
    dialog.querySelector("textarea").rows = row.openingNoteRows;
  }
}

document.addEventListener("turbo:before-frame-render", (event) => {
  const { target, detail } = event;
  if (!isDrawer(target)) return;

  if (givenUp) {
    detail.render = () => {};
    return;
  }
  const dialog = opened();
  const loaded = detail.newFrame.querySelector("dialog");
  if (!dialog?.open || !loaded) return;

  detail.render = () => fill(dialog, loaded);

  // Not under a sheet still on its way up: it would jump into place.
  const sliding = dialog
    .getAnimations({ subtree: true })
    .filter(
      ({ transitionProperty }) =>
        transitionProperty === "translate" ||
        transitionProperty === "transform",
    );
  if (sliding.length > 0) {
    event.preventDefault();
    Promise.allSettled(sliding.map(({ finished }) => finished)).then(() =>
      detail.resume(),
    );
  }
});

function fill(dialog, loaded) {
  if (!dialog.open) return;

  for (const { name } of [...dialog.attributes]) {
    if (name !== "open" && !loaded.hasAttribute(name)) {
      dialog.removeAttribute(name);
    }
  }
  for (const { name, value } of loaded.attributes) {
    if (dialog.getAttribute(name) !== value) dialog.setAttribute(name, value);
  }
  dialog.replaceChildren(...loaded.childNodes);
  if (
    !dialog.contains(document.activeElement) ||
    document.activeElement === dialog
  ) {
    dialog.querySelector("[autofocus], button")?.focus();
  }
}

// Before connection_errors.js looks for the window to put its message into.
document.addEventListener(
  "turbo:fetch-request-error",
  ({ target }) => {
    if (isDrawer(target)) giveUp();
  },
  { capture: true },
);
document.addEventListener(
  "turbo:before-fetch-response",
  ({ target, detail }) => {
    if (!isDrawer(target)) return;

    const { serverError, location } = detail.fetchResponse;
    if (serverError || location.pathname === SIGN_IN_PATH) giveUp();
  },
  { capture: true },
);
