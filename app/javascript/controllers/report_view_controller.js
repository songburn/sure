import { Controller } from "@hotwired/stimulus";

// Connects to data-controller="report-view"
//
// Shows one of several views of the same figures. The choice stays on this
// device, so a phone and a computer can each keep their own.
export default class extends Controller {
  static targets = ["button", "panel"];
  static values = { key: String };

  connect() {
    const saved = this.#read();
    if (this.panelTargets.some((panel) => panel.dataset.view === saved)) {
      this.#show(saved);
    }
  }

  choose(event) {
    const { view } = event.currentTarget.dataset;
    this.#show(view);
    try {
      localStorage.setItem(this.keyValue, view);
    } catch {
      // Private browsing: the choice lasts until the page is left.
    }
  }

  #show(view) {
    for (const panel of this.panelTargets) {
      panel.hidden = panel.dataset.view !== view;
    }
    for (const button of this.buttonTargets) {
      const active = button.dataset.view === view;
      button.classList.toggle("segmented-control__segment--active", active);
      button.setAttribute("aria-pressed", active.toString());
    }
  }

  #read() {
    try {
      return localStorage.getItem(this.keyValue);
    } catch {
      return null;
    }
  }
}
