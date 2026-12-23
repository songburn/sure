import { Controller } from "@hotwired/stimulus";

// Expense / income tabs render as a DS::SegmentedControl. Switching is
// client-side here: it updates the form's hidden nature field and flips the
// active segment without navigating (the href is a progressive-enhancement
// fallback). Transfer is a plain link to the transfer form. Every switch is
// announced with "changed", which the category select arranges its menu by.
export default class extends Controller {
  static targets = ["tab", "natureField"];

  selectTab(event) {
    event.preventDefault();
    this.chosenByHand = true;
    this.#activate(event.currentTarget);
  }

  // A category of income means income, and another choice takes that back.
  // The type chosen by hand stays: income in a category of spending is a refund.
  followCategory({ target, detail: { side } }) {
    if (this.chosenByHand) return;
    if (target.closest("dialog") !== this.element.closest("dialog")) return;

    const income = side === "inflow";
    if (income === (this.natureFieldTarget.value === "inflow")) return;
    if (!income && !this.followed) return;

    this.followed = income;
    const nature = income ? "inflow" : "outflow";
    this.#activate(
      this.tabTargets.find((tab) => tab.dataset.nature === nature),
    );
  }

  announce() {
    const nature = this.natureFieldTarget.value;
    this.dispatch("changed", { detail: { nature } });
  }

  #activate(selectedTab) {
    this.natureFieldTarget.value = selectedTab.dataset.nature;

    this.tabTargets.forEach((tab) => {
      const isActive = tab === selectedTab;
      tab.classList.toggle("segmented-control__segment--active", isActive);
      if (isActive) {
        tab.setAttribute("aria-current", "true");
      } else {
        tab.removeAttribute("aria-current");
      }
    });

    this.announce();
  }
}
