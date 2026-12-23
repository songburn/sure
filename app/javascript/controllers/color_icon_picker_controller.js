import { Controller } from "@hotwired/stimulus";

// Previews the color and the icon picked in a category or goal form.
export default class extends Controller {
  static targets = ["avatar", "details", "icon", "selection", "popup"];

  connect() {
    this.selectedIcon = null;
    this.detailsTarget.addEventListener("toggle", this.updatePopupPosition);
    document.addEventListener("mousedown", this.handleOutsideClick);
  }

  disconnect() {
    this.detailsTarget.removeEventListener("toggle", this.updatePopupPosition);
    document.removeEventListener("mousedown", this.handleOutsideClick);
  }

  // The `css` param is the color as displayed: it may hold a shade per theme,
  // while the value of the radio is the hex to store.
  handleColorChange({ params: { css } }) {
    // Update the `--avatar-color` CSS variable instead of overriding
    // `style.color` / `style.backgroundColor` directly. The `.goal-avatar`
    // class does theme-aware `color-mix` work off the variable (light mode
    // darkens the letter, dark mode uses the full color) — overriding the
    // resolved values inline killed that contrast logic.
    this.avatarTarget.style.setProperty("--avatar-color", css);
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
    this.avatarTarget.innerHTML = "";
    iconSVG.style.padding = "0px";
    iconSVG.classList.add("w-8", "h-8");
    this.avatarTarget.appendChild(iconSVG);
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
    popup.style.top = "";
    popup.style.bottom = "";

    const rect = popup.getBoundingClientRect();
    const overflow = rect.bottom > window.innerHeight;

    if (overflow) {
      popup.style.bottom = "0px";
    }
  };
}
