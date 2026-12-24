import { SIGN_IN_PATH } from "utils/connection_errors";

// Shows a category picked in the list's menu at once. Turbo still sends the choice, and its answer
// draws the row anew; one that failed gives the row its old category back, and connection_errors.js
// says why.

// How the cells looked before the first choice the server has not confirmed.
const before = new Map();

function cellsOf(form) {
  const menu = form.closest('[id*="category_menu_"]');
  const id = menu?.id.match(
    /category_menu_(?:mobile|desktop)_transaction_(.+)$/,
  )?.[1];
  if (!id) return null;

  const trigger = (variant) =>
    document.querySelector(
      `#category_menu_${variant}_transaction_${CSS.escape(id)} [data-ds--popover-target="button"]`,
    );
  return {
    id,
    menu,
    cells: [
      trigger("mobile"),
      trigger("desktop"),
      document.getElementById(`category_name_mobile_${id}`),
    ].filter(Boolean),
  };
}

const isChoice = (form) =>
  form instanceof HTMLFormElement &&
  form.closest('turbo-frame#category_dropdown [role="option"]');

document.addEventListener("turbo:submit-start", ({ target: form }) => {
  if (!isChoice(form)) return;

  const row = cellsOf(form);
  const badge = form.querySelector("[style]");
  if (!row || !badge) return;

  if (!before.has(row.id)) {
    before.set(
      row.id,
      row.cells.map((cell) => cell.innerHTML),
    );
  }
  for (const cell of row.cells) {
    if (cell.id) {
      cell.textContent = badge.textContent.trim();
    } else {
      paint(cell, badge);
    }
  }

  // The panel stays in the page, hidden: Turbo reports to the form inside it.
  const popover = form.closest('[data-controller~="DS--popover"]');
  window.Stimulus.getControllerForElementAndIdentifier(
    popover,
    "DS--popover",
  )?.close();
});

// A cell holds the round icon of a phone, the badge of a computer, or both.
function paint(cell, badge) {
  for (const shown of cell.querySelectorAll("span[style]")) {
    const icon = shown.querySelector("svg");
    const picked = badge.querySelector("svg");
    if (shown.querySelector('[data-testid="category-name"]')) {
      shown.replaceWith(badge.cloneNode(true));
    } else {
      const { color } = badge.style;
      shown.style.color = color;
      shown.style.backgroundColor =
        shown.style.borderColor = `color-mix(in oklab, ${color} 10%, transparent)`;
      const copy = picked?.cloneNode(true);
      if (copy && icon) copy.setAttribute("class", icon.getAttribute("class"));
      shown.replaceChildren(...(copy ? [copy] : []));
    }
  }
}

document.addEventListener("turbo:submit-end", ({ target: form, detail }) => {
  // Neither made nor failed: another choice in the same row took its place.
  if (!isChoice(form) || detail.success === undefined) return;

  const row = cellsOf(form);
  if (!row || !before.has(row.id)) return;

  const { redirected, location } = detail.fetchResponse ?? {};
  const signedOut = redirected && location.pathname === SIGN_IN_PATH;
  if (!detail.success || signedOut) {
    row.cells.forEach((cell, index) => {
      cell.innerHTML = before.get(row.id)[index];
    });
  }
  before.delete(row.id);
});
