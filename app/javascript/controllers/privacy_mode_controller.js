import { Controller } from "@hotwired/stimulus"

// Privacy Mode Controller
// Toggles visibility of balances and totals across the page.
// Elements with class "privacy-sensitive" show dots when active, unless
// "privacy-open" is on them or around them (see privacy-mode.css).
// State persists in localStorage so it survives page navigations.
// A synchronous inline script in <head> pre-applies the class to prevent
// a flash of the amounts on first paint (see _privacy_mode_check.html.erb).
// The same class picks the icon of the button (see privacy-mode.css).
export default class extends Controller {
  static targets = ["toggle"]

  connect() {
    this.active = localStorage.getItem("privacyMode") === "true"
    this._apply()
  }

  toggle() {
    this.active = !this.active
    localStorage.setItem("privacyMode", this.active.toString())
    this._apply()
  }

  _apply() {
    if (this.active) {
      document.documentElement.classList.add("privacy-mode")
    } else {
      document.documentElement.classList.remove("privacy-mode")
    }

    // Update button state
    this.toggleTargets.forEach((el) => {
      el.setAttribute("aria-pressed", this.active.toString())
    })
  }
}