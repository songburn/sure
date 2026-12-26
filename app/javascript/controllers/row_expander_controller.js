import { Controller } from "@hotwired/stimulus";

// Connects to data-controller="row-expander", on the button that reveals a
// table row belonging to another row: the per-account positions under a
// consolidated holding on the portfolio page. A <details> element cannot live
// inside a <table>, so the button names its detail row through aria-controls,
// toggles that row's `hidden` attribute and mirrors the state in
// aria-expanded. Nothing is persisted.
//
// `replaces` selects rows of the same table that the detail row stands in for:
// they are hidden while it is open.
export default class extends Controller {
  static values = { replaces: String };

  toggle() {
    const row = document.getElementById(
      this.element.getAttribute("aria-controls"),
    );
    if (!row) return;

    const willExpand = row.hidden;
    row.hidden = !willExpand;
    if (this.replacesValue) {
      const replaced = row.parentElement.querySelectorAll(this.replacesValue);
      for (const other of replaced) other.hidden = willExpand;
    }
    this.element.setAttribute("aria-expanded", String(willExpand));
    this.element.classList.toggle("rotate-90", willExpand);
  }
}
