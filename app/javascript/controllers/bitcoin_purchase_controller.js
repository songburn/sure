import { Controller } from "@hotwired/stimulus";

// Connects to data-controller="bitcoin-purchase"
// Asks how much BTC a transfer bought once it goes to an account that can hold it.
export default class extends Controller {
  static targets = ["fields"];
  static values = { accounts: Array };

  connect() {
    this.toggle();
  }

  toggle() {
    const destination = this.element.elements["transfer[to_account_id]"]?.value;
    const shown = this.accountsValue.includes(destination);

    this.fieldsTarget.classList.toggle("hidden", !shown);
    for (const input of this.fieldsTarget.querySelectorAll("input")) {
      input.disabled = !shown;
    }
  }
}
