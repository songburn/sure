import { Controller } from "@hotwired/stimulus";

// The search of the transactions page. On a phone it is an icon that opens
// into a field over the toolbar; what was typed is searched on Enter or when
// the field is left.
export default class extends Controller {
  static targets = ["field"];

  // The tap on Cancel leaves the field first, and must win over the search.
  static LEAVE_DELAY = 250;

  disconnect() {
    clearTimeout(this.leaving);
  }

  open() {
    this.element.dataset.searching = "true";
    this.fieldTarget.focus();
  }

  cancel(event) {
    clearTimeout(this.leaving);
    this.fieldTarget.value = this.applied;
    // Without a search in force there is nothing to load again.
    if (this.applied) return;

    event.preventDefault();
    this.element.dataset.searching = "false";
  }

  submitOnLeave() {
    clearTimeout(this.leaving);
    this.leaving = setTimeout(() => {
      if (this.fieldTarget.value.trim() !== this.applied) {
        this.element.requestSubmit();
      }
    }, this.constructor.LEAVE_DELAY);
  }

  get applied() {
    return this.fieldTarget.defaultValue;
  }
}
