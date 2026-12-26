import { Controller } from "@hotwired/stimulus";
import { appear, drawn, shrinkAway, still } from "utils/motion";
import { dim, inSight, undim } from "utils/page_motion";
import { fillForm, loadRest, restIsReady } from "utils/phone_entry_rest";
import { expectKeyboard } from "utils/phone_keyboard";

// Lets the page be drawn first.
const LOAD_DELAY_MS = 300;
// A finger that let go of the button has made its tap by then, if it was one.
const TAP_WAIT_MS = 500;

// Opens the ready form of a new operation. All of it happens during the tap:
// iOS shows the keyboard only for a field focused then, not after a request.
//
// That focus holds the page still for a tenth of a second or more, before the form is drawn. A
// movement started earlier goes on meanwhile, so the button and the page start theirs as soon as
// the finger lets go.
export default class extends Controller {
  static targets = ["template"];
  static values = { restUrl: String, version: String };

  connect() {
    window.addEventListener("online", this.#load);
  }

  disconnect() {
    window.removeEventListener("online", this.#load);
    clearTimeout(this.loadTimer);
    this.#comeBack();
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

  release({ currentTarget: button, clientX, clientY }) {
    if (still()) return;
    if (!button.contains(document.elementFromPoint(clientX, clientY))) return;

    this.#comeBack();
    this.leaving = shrinkAway(button);
    dim();
    this.tapTimer = setTimeout(this.#comeBack, TAP_WAIT_MS);
  }

  open(event) {
    const frame = document.getElementById("modal");
    const source = this.#form;
    if (!frame || !source) return;

    event.preventDefault();
    clearTimeout(this.tapTimer);
    const dialog = document.importNode(source, true);
    expectKeyboard(dialog);
    frame.replaceChildren(dialog);
    dialog.showModal();
    dialog.querySelector('[data-phone-entry-target="amount"]').focus();
    const covered = drawn();
    if (!still()) appear(this.#rowsOf(dialog), { after: covered });
    covered.then(this.#comeBack);
    this.#load();
  }

  // The button and the page behind it, as they were.
  #comeBack = () => {
    clearTimeout(this.tapTimer);
    this.leaving?.cancel();
    this.leaving = null;
    undim();
  };

  #rowsOf(dialog) {
    const flat = (element) =>
      getComputedStyle(element).display === "contents"
        ? [...element.children].flatMap(flat)
        : [element];
    return [
      ...[...dialog.querySelector("form").children].flatMap(flat),
      dialog.querySelector("button[type=submit][form]"),
    ].filter(
      // The screens that slide over the form wait beside it, invisible.
      (row) =>
        inSight(row) && row.checkVisibility({ visibilityProperty: true }),
    );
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
