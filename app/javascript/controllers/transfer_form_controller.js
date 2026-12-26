import ExchangeRateFormController from "controllers/exchange_rate_form_controller";

// Connects to data-controller="transfer-form"
export default class extends ExchangeRateFormController {
  static targets = [
    ...ExchangeRateFormController.targets,
    "fromAccount",
    "toAccount",
    "currency",
    "fees"
  ];
  // Recorded: the fields save themselves, and what arrived says the rate already.
  static values = { recorded: Boolean };

  connect() {
    if (!this.recordedValue) return super.connect();

    this.dialog = this.element.closest("dialog");
    this.dialog.addEventListener("close", this.#refreshPage);
    // Locked, it has no fields to save.
    if (!this.hasRequiredExchangeRateTargets()) return;

    this.activeTab = "convert";
    this.savedAmount = this.amountTarget.value;
    this.pair = this.#pair;
    this.rates = new Map();
    this.#rememberRate();
    this.#leaveOutChosen();
    if (this.#exchanged) this.#showRate(this.rates.get(this.pair));
  }

  disconnect() {
    this.dialog?.removeEventListener("close", this.#refreshPage);
  }

  // Drawn again after a change is saved, by when another account may be chosen.
  feesTargetConnected() {
    this.#showFeeCurrencies();
  }

  // A recorded transfer keeps its rate until it is between other currencies. Swapped, or back between
  // those it had before, it goes on with the rate it had then.
  checkCurrencyDifference() {
    this.#leaveOutChosen();
    this.#showCurrency();
    this.#showFeeCurrencies();
    if (this.recordedValue) {
      if (this.pair === this.#pair) return this.save();
      this.pair = this.#pair;
      if (this.#exchanged && this.rates.has(this.pair)) {
        this.#showRate(this.rates.get(this.pair));
        return this.save();
      }
    }
    super.checkCurrencyDifference();
  }

  showExchangeRateField(rate) {
    super.showExchangeRateField(rate);
    if (this.recordedValue) this.save();
  }

  // Saved all the same: the server says that it needs a rate.
  showManualExchangeRateField() {
    super.showManualExchangeRateField();
    if (this.recordedValue) this.save();
  }

  hideExchangeRateField() {
    if (this.recordedValue && this.#exchanged) {
      return this.showManualExchangeRateField();
    }
    super.hideExchangeRateField();
    if (this.recordedValue) this.save();
  }

  // The other tab starts with what this one shows, not empty as in a new transfer.
  onExchangeRateTabClick(event) {
    const received = Number.parseFloat(
      this.convertDestinationDisplayTarget.textContent,
    );
    const before = this.activeTab;
    super.onExchangeRateTabClick(event);
    if (!this.recordedValue || this.activeTab === before) return;

    if (this.activeTab === "convert") {
      if (this.rates.has(this.pair)) this.#showRate(this.rates.get(this.pair));
    } else if (received) {
      this.destinationAmountTarget.value = received;
      this.calculateRateFromAmounts();
    }
  }

  // All that depends on each other goes at once.
  save() {
    if (!this.recordedValue) return;

    this.#rememberRate();
    this.savedAmount = this.amountTarget.value;
    this.amountTarget.form.requestSubmit();
  }

  saveAmount() {
    if (this.amountTarget.value !== this.savedAmount) this.save();
  }

  // The rows behind may belong under another day or on another page by now.
  saved({ detail: { success } }) {
    this.changed ||= success;
    if (!this.dialog.open) this.#refreshPage();
  }

  #refreshPage = () => {
    if (!this.changed) return;

    this.changed = false;
    window.Turbo.visit(window.location.href, { action: "replace" });
  };

  #rememberRate() {
    const rate = Number(this.exchangeRateFieldTarget.value);
    if (!rate) return;

    this.rates.set(this.pair, rate);
    this.rates.set(this.pair.split(">").reverse().join(">"), 1 / rate);
  }

  #showRate(rate) {
    [this.sourceCurrency, this.destinationCurrency] = this.pair.split(">");
    super.showExchangeRateField(rate);
  }

  get #pair() {
    return this.#accounts
      .map(({ value }) => this.accountCurrenciesValue[value])
      .join(">");
  }

  get #exchanged() {
    const [from, to] = this.#pair.split(">");
    return from !== to;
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

  // Each fee is paid from the account on its side. A locked transfer has no accounts to follow.
  #showFeeCurrencies() {
    if (!this.hasFeesTarget || !this.hasFromAccountTarget) return;

    const symbols = JSON.parse(this.feesTarget.dataset.symbols);
    const [from, to] = this.#accounts;
    for (const [side, account] of Object.entries({ from, to })) {
      this.feesTarget.querySelector(`[data-side="${side}"]`).textContent =
        symbols[account.value] ?? "";
    }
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
