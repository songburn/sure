import { Controller } from "@hotwired/stimulus";
import { fillForm, loadRest, restIsReady } from "utils/phone_entry_rest";

// Lets the page be drawn first.
const LOAD_DELAY_MS = 300;

// Opens the ready form of a new operation. All of it happens during the tap:
// iOS shows the keyboard only for a field focused then, not after a request.
export default class extends Controller {
  static targets = ["template"];
  static values = { restUrl: String, version: String };

  connect() {
    window.addEventListener("online", this.#load);
  }

  disconnect() {
    window.removeEventListener("online", this.#load);
    clearTimeout(this.loadTimer);
  }

  // Also after a refresh of the page that brought another version.
  versionValueChanged() {
    if (!this.hasRestUrlValue) return;

    clearTimeout(this.loadTimer);
    if (restIsReady(this.versionValue)) {
      this.#fill();
    } else {
      this.loadTimer = setTimeout(this.#load, LOAD_DELAY_MS);
    }
  }

  open(event) {
    const frame = document.getElementById("modal");
    const source = this.#form;
    if (!frame || !source) return;

    event.preventDefault();
    const dialog = document.importNode(source, true);
    frame.replaceChildren(dialog);
    dialog.showModal();
    dialog.querySelector('[data-phone-entry-target="amount"]').focus();
    this.#load();
  }

  #load = async () => {
    if (!this.hasRestUrlValue) return;

    if (await loadRest(this.restUrlValue, this.versionValue)) this.#fill();
  };

  #fill() {
    const open = document.querySelector(
      "#modal dialog[data-phone-entry-deferred]",
    );
    for (const form of [this.#form, open]) {
      if (form) fillForm(form);
    }
  }

  get #form() {
    return this.templateTarget.content.querySelector("dialog");
  }
}
