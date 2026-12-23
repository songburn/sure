import { Controller } from "@hotwired/stimulus";

// Opens the ready form of a new operation. All of it happens during the tap:
// iOS shows the keyboard only for a field focused then, not after a request.
export default class extends Controller {
  static targets = ["template"];

  open(event) {
    const frame = document.getElementById("modal");
    const source = this.templateTarget.content.querySelector("dialog");
    if (!frame || !source) return;

    event.preventDefault();
    const dialog = document.importNode(source, true);
    frame.replaceChildren(dialog);
    dialog.showModal();
    dialog.querySelector('[data-phone-entry-target="amount"]').focus();
  }
}
