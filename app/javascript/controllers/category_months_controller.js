import { Controller } from "@hotwired/stimulus";

// Connects to data-controller="category-months"
//
// The columns of one category's spending by month in Reports. Pressing a
// column puts its amounts in the list below in place of the period's, and
// points the links at its days; pressing it again brings the period back.
// `views` holds the ready texts: the period's first, then each column's.
export default class extends Controller {
  static targets = [
    "columns",
    "caption",
    "average",
    "amount",
    "share",
    "link",
    "linkText",
  ];
  static values = { views: Array };

  choose({ target }) {
    const pressed = target.closest("button");
    if (!pressed) return;

    const selected = pressed.getAttribute("aria-pressed") !== "true";
    const columns = [...this.columnsTarget.children];
    for (const column of columns) {
      column.setAttribute(
        "aria-pressed",
        String(selected && column === pressed),
      );
    }
    this.element.toggleAttribute("data-selected", selected);
    this.#show(this.viewsValue[selected ? columns.indexOf(pressed) + 1 : 0]);
  }

  #show(view) {
    const [caption, amount] = this.captionTarget.children;
    caption.textContent = view.caption ?? "";
    amount.textContent = view.amount ?? "";
    this.captionTarget.hidden = !view.caption;
    this.averageTarget.hidden = Boolean(view.caption);
    view.parts.forEach(([amount, share], i) => {
      this.amountTargets[i].textContent = amount;
      this.shareTargets[i].textContent = share;
    });
    if (this.hasLinkTextTarget) this.linkTextTarget.textContent = view.link;
    for (const link of this.linkTargets) this.#pointAt(link, view);
  }

  // The link's own dates are the period's, kept to go back to.
  #pointAt(link, { start, finish }) {
    link.dataset.periodHref ??= link.getAttribute("href");
    const url = new URL(link.dataset.periodHref, window.location.origin);
    if (start) {
      url.searchParams.set("q[start_date]", start);
      url.searchParams.set("q[end_date]", finish);
    }
    link.setAttribute("href", url.pathname + url.search);
  }
}
