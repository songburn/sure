import ExchangeRateFormController from "controllers/exchange_rate_form_controller";

// Connects to data-controller="transfer-form"
export default class extends ExchangeRateFormController {
  static targets = [
    ...ExchangeRateFormController.targets,
    "fromAccount",
    "toAccount",
    "currency"
  ];

  checkCurrencyDifference() {
    this.#leaveOutChosen();
    this.#showCurrency();
    super.checkCurrencyDifference();
  }

  // Both lists hold the same accounts, so what they show changes places as it is: the choice, or none
  // yet, along with the mark in the list.
  swapAccounts() {
    const inputs = this.#accounts;
    const parts = inputs.map((input) => [
      this.#button(input),
      this.#list(input),
    ]);
    const values = inputs.map(({ value }) => value);
    const contents = parts.map((pair) =>
      pair.map((part) => [...part.childNodes]),
    );

    inputs.forEach((input, side) => {
      const other = 1 - side;
      input.value = values[other];
      parts[side].forEach((part, index) => {
        part.replaceChildren(...contents[other][index]);
      });
    });
    this.fromAccountTarget.dispatchEvent(
      new Event("change", { bubbles: true }),
    );
  }

  // A hidden field is not checked by the browser: the list of the missing account opens instead.
  requireAccounts(event) {
    const missing = this.#accounts.find(({ value }) => value === "");
    if (!missing) return;

    event.preventDefault();
    this.#button(missing).click();
  }

  // Money does not go to the account it leaves.
  #leaveOutChosen() {
    const [from, to] = this.#accounts;
    for (const [input, other] of [
      [from, to],
      [to, from],
    ]) {
      for (const option of this.#list(input).children) {
        option.hidden = option.dataset.value === other.value;
      }
    }
  }

  get #accounts() {
    return [this.fromAccountTarget, this.toAccountTarget];
  }

  #button(input) {
    return input
      .closest('[data-controller~="select"]')
      .querySelector('[data-select-target="button"]');
  }

  #list(input) {
    return input
      .closest('[data-controller~="select"]')
      .querySelector('[data-select-target="content"]');
  }

  // The amount field of the phone's window follows this one, see money_field_controller.
  #showCurrency() {
    const currency = this.accountCurrenciesValue[this.fromAccountTarget.value];
    if (!this.hasCurrencyTarget || !currency) return;
    if (this.currencyTarget.value === currency) return;

    this.currencyTarget.value = currency;
    this.currencyTarget.dispatchEvent(new Event("change", { bubbles: true }));
  }

  hasRequiredExchangeRateTargets() {
    if (!this.hasFromAccountTarget || !this.hasToAccountTarget || !this.hasDateTarget) {
      return false;
    }

    return true;
  }

  getExchangeRateContext() {
    if (!this.hasRequiredExchangeRateTargets()) {
      return null;
    }

    const fromAccountId = this.fromAccountTarget.value;
    const toAccountId = this.toAccountTarget.value;
    const date = this.dateTarget.value;

    if (!fromAccountId || !toAccountId) {
      return null;
    }

    const fromCurrency = this.accountCurrenciesValue[fromAccountId];
    const toCurrency = this.accountCurrenciesValue[toAccountId];

    if (!fromCurrency || !toCurrency) {
      return null;
    }

    return {
      fromCurrency,
      toCurrency,
      date
    };
  }

  isCurrentExchangeRateState(fromCurrency, toCurrency, date) {
    if (!this.hasRequiredExchangeRateTargets()) {
      return false;
    }

    const currentFromAccountId = this.fromAccountTarget.value;
    const currentToAccountId = this.toAccountTarget.value;
    const currentFromCurrency = this.accountCurrenciesValue[currentFromAccountId];
    const currentToCurrency = this.accountCurrenciesValue[currentToAccountId];
    const currentDate = this.dateTarget.value;

    return fromCurrency === currentFromCurrency && toCurrency === currentToCurrency && date === currentDate;
  }
}
