import { Controller } from "@hotwired/stimulus";

// The strip where iOS starts its own swipe, which would leave the whole page.
const SYSTEM_SWIPE_EDGE = 20;
// A finger that moved less has not chosen between scrolling and swiping.
const START = 10;
// The share of the width, or the speed in pixels per millisecond, that means "back".
const SHARE = 0.33;
const SPEED = 0.5;

// A screen laid over the page follows the finger to the right and asks to be
// closed with `swipe-back:back`. Sits on the screen itself, which needs
// `touch-pan-y`; while it is a popup narrower than the window, it stays put.
export default class extends Controller {
  connect() {
    this.element.addEventListener("touchstart", this.#start, {
      passive: false,
    });
    this.element.addEventListener("touchmove", this.#move, { passive: false });
    this.element.addEventListener("touchend", this.#end);
    this.element.addEventListener("touchcancel", this.#release);
  }

  disconnect() {
    this.element.removeEventListener("touchstart", this.#start);
    this.element.removeEventListener("touchmove", this.#move);
    this.element.removeEventListener("touchend", this.#end);
    this.element.removeEventListener("touchcancel", this.#release);
    this.#release();
  }

  #start = (event) => {
    if (event.touches.length > 1) return this.#release();
    if (this.element.offsetWidth < window.innerWidth) return;

    const [{ clientX, clientY }] = event.touches;
    if (clientX < SYSTEM_SWIPE_EDGE && event.cancelable) event.preventDefault();
    this.touch = {
      x: clientX,
      y: clientY,
      at: event.timeStamp,
      distance: 0,
      moving: false,
    };
  };

  #move = (event) => {
    if (!this.touch) return;

    const [{ clientX, clientY }] = event.touches;
    const x = clientX - this.touch.x;
    const y = Math.abs(clientY - this.touch.y);
    if (!this.touch.moving) {
      if (Math.max(Math.abs(x), y) < START) return;
      if (x <= y) return this.#release();
      this.touch.moving = true;
    }

    if (event.cancelable) event.preventDefault();
    this.touch.distance = Math.max(x, 0);
    this.element.style.transition = "none";
    this.element.style.translate = `${this.touch.distance}px`;
  };

  #end = ({ timeStamp }) => {
    if (!this.touch) return;

    const { at, distance } = this.touch;
    const back =
      distance > this.element.offsetWidth * SHARE ||
      distance / (timeStamp - at) > SPEED;
    this.#release();
    if (back) this.dispatch("back", { detail: { distance } });
  };

  // Without these styles the screen slides from under the finger to its place.
  #release = () => {
    this.touch = null;
    this.element.style.transition = "";
    this.element.style.translate = "";
  };
}
