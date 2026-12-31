import { Controller } from "@hotwired/stimulus";

// One button chooses files and sends them at once. The answer replaces the whole element
// (transactions/_attachments), so only what goes wrong on the way is dealt with here.
export default class extends Controller {
  static targets = ["input", "button", "error"];
  static values = {
    maxFiles: Number,
    maxSize: Number,
    busy: String,
    tooMany: String,
    tooLarge: String,
    failed: String,
  };

  choose() {
    this.inputTarget.click();
  }

  send() {
    const files = Array.from(this.inputTarget.files);
    if (files.length === 0) return;

    if (files.length > this.maxFilesValue)
      return this.refuse(this.tooManyValue);
    if (files.some((file) => file.size > this.maxSizeValue)) {
      return this.refuse(this.tooLargeValue);
    }

    this.errorTarget.hidden = true;
    this.idleLabel = this.label.textContent;
    this.label.textContent = this.busyValue;
    this.element.requestSubmit();
    this.buttonTarget.disabled = true;
  }

  sent({ detail: { success } }) {
    if (success) return;

    this.label.textContent = this.idleLabel;
    this.buttonTarget.disabled = false;
    this.refuse(this.failedValue);
  }

  // What DS::Button puts its text in.
  get label() {
    return this.buttonTarget.querySelector("span");
  }

  // Emptied, so that choosing the same file again is a change.
  refuse(message) {
    this.inputTarget.value = "";
    this.errorTarget.textContent = message;
    this.errorTarget.hidden = false;
  }
}
