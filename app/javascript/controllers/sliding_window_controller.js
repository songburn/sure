import { Controller } from "@hotwired/stimulus";
import { closeWindow } from "utils/motion";

const SIDE_BY_SIDE = "(min-width: 64rem)";

// Beside DS--dialog, which closes at once: on a phone the window goes the way it came, down off the
// screen, whether by «×» or by a tap beside it.
export default class extends Controller {
  // Before the tap that may close it, when the other controller is surely there.
  takeOver() {
    const dialog = this.application.getControllerForElementAndIdentifier(
      this.element,
      "DS--dialog",
    );
    if (dialog) dialog.close = () => this.#close();
  }

  #close() {
    if (window.matchMedia(SIDE_BY_SIDE).matches) this.element.close();
    else closeWindow(this.element);
  }
}
