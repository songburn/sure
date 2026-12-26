import { Controller } from "@hotwired/stimulus";
import { timing } from "utils/motion_tokens";

const KEYBOARD_MIN_HEIGHT = 150;

// Previews the color and the icon picked in a category or goal form.
export default class extends Controller {
  static targets = [
    "avatar",
    "details",
    "icon",
    "popup",
    "scroller",
    "selection",
  ];

  connect() {
    this.selectedIcon = null;
    this.detailsTarget.addEventListener("toggle", this.updatePopupPosition);
    document.addEventListener("mousedown", this.handleOutsideClick);
    window.visualViewport?.addEventListener("resize", this.fitAboveKeyboard);
    window.visualViewport?.addEventListener("scroll", this.fitAboveKeyboard);
  }

  disconnect() {
    this.detailsTarget.removeEventListener("toggle", this.updatePopupPosition);
    document.removeEventListener("mousedown", this.handleOutsideClick);
    window.visualViewport?.removeEventListener("resize", this.fitAboveKeyboard);
    window.visualViewport?.removeEventListener("scroll", this.fitAboveKeyboard);
  }

  // Opened by hand, so that the screen on a phone starts to slide in at once:
  // the `toggle` event comes a frame later.
  open(event) {
    if (this.detailsTarget.open || !event.target.closest("summary")) return;

    event.preventDefault();
    this.detailsTarget.open = true;
    this.slide("100%", "0px");
  }

  // From the Back button, or from a swipe that has already moved the screen.
  async close({ detail }) {
    document.activeElement?.blur();
    await this.slide(`${detail?.distance ?? 0}px`, "100%");
    this.detailsTarget.open = false;
  }

  // The `css` param is the color as displayed: it may hold a shade per theme,
  // while the value of the radio is the hex to store.
  handleColorChange({ params: { css } }) {
    // Update the `--avatar-color` CSS variable instead of overriding
    // `style.color` / `style.backgroundColor` directly. The `.goal-avatar`
    // class does theme-aware `color-mix` work off the variable (light mode
    // darkens the letter, dark mode uses the full color) — overriding the
    // resolved values inline killed that contrast logic.
    for (const avatar of this.avatarTargets) {
      avatar.style.setProperty("--avatar-color", css);
    }
    this.updateSelectedIconColor();
  }

  handleIconColorChange(e) {
    this.selectedIcon = e.target;

    this.iconTargets.forEach((icon) => {
      const iconWrapper = icon.nextElementSibling;
      iconWrapper.style.removeProperty("background-color");
      iconWrapper.style.removeProperty("color");
    });

    this.updateSelectedIconColor();
  }

  handleIconChange(e) {
    const iconSVG = e.currentTarget
      .closest("label")
      .querySelector("svg")
      .cloneNode(true);
    iconSVG.style.padding = "0px";
    iconSVG.classList.add("w-8", "h-8");
    for (const avatar of this.avatarTargets) {
      avatar.replaceChildren(iconSVG.cloneNode(true));
    }
  }

  updateSelectedIconColor() {
    if (!this.selectedIcon) return;

    const color = this.avatarTarget.style.getPropertyValue("--avatar-color");
    const iconWrapper = this.selectedIcon.nextElementSibling;
    iconWrapper.style.backgroundColor = `color-mix(in oklab, ${color} 10%, transparent)`;
    iconWrapper.style.color = color;
  }

  handleParentChange(e) {
    const parent = e.currentTarget.value;
    const display =
      typeof parent === "string" && parent !== "" ? "none" : "flex";
    this.selectionTarget.style.display = display;
  }

  handleOutsideClick = (event) => {
    if (this.detailsTarget.open && !this.detailsTarget.contains(event.target)) {
      this.detailsTarget.open = false;
    }
  };

  updatePopupPosition = () => {
    const popup = this.popupTarget;
    popup.style.height = "";
    popup.style.top = "";
    popup.style.bottom = "";

    const rect = popup.getBoundingClientRect();
    const overflow = rect.bottom > window.innerHeight;

    if (overflow) {
      popup.style.bottom = "0px";
    }
  };

  // iOS lays the keyboard over the page without resizing it. The search moves
  // to the top of what is left, with the icons it finds below.
  fitAboveKeyboard = () => {
    if (!this.detailsTarget.open || !this.isScreen) return;

    const { height, offsetTop } = window.visualViewport;
    const { style } = this.popupTarget;
    const keyboard = window.innerHeight - height > KEYBOARD_MIN_HEIGHT;
    const opened = keyboard && style.height === "";
    style.height = keyboard ? `${height}px` : "";
    style.top = keyboard ? `${offsetTop}px` : "";

    const field = document.activeElement;
    if (opened && this.scrollerTarget.contains(field)) {
      this.scrollerTarget.scrollTop +=
        field.getBoundingClientRect().top -
        this.scrollerTarget.getBoundingClientRect().top;
    }
  };

  slide(from, to) {
    if (
      !this.isScreen ||
      window.matchMedia("(prefers-reduced-motion: reduce)").matches
    )
      return;

    return this.popupTarget.animate(
      { translate: [from, to] },
      timing("window"),
    ).finished;
  }

  // On a phone the category form shows the popup as a screen of its own.
  get isScreen() {
    return (
      this.hasScrollerTarget &&
      this.popupTarget.offsetWidth >= window.innerWidth
    );
  }
}
