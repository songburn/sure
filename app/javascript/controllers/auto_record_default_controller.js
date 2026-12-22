import { Controller } from "@hotwired/stimulus";

// Automatic recording is on by default for a subscription: picking that type in
// the bill form switches it on, another type switches it off again. Once the
// user has touched the switch, their choice stays.
export default class extends Controller {
  static targets = ["toggle"];
  static values = { typeField: String };

  connect() {
    this.element
      .closest("form")
      ?.addEventListener("change", this.followType);
  }

  disconnect() {
    this.element
      .closest("form")
      ?.removeEventListener("change", this.followType);
  }

  choose() {
    this.chosen = true;
  }

  followType = (event) => {
    if (this.chosen || event.target.name !== this.typeFieldValue) return;

    this.toggleTarget.checked = event.target.value === "subscription";
  };
}
