import { Controller } from "@hotwired/stimulus";

// The choice of a currency on a screen of its own, for phones, where the list of a select cannot be
// searched. The select stays hidden in the form and keeps the value; the rows are made of its options.
export default class extends Controller {
  static targets = [
    "button",
    "list",
    "row",
    "screen",
    "search",
    "section",
    "select",
  ];
  static values = { locale: String };

  open() {
    if (!this.listTarget.querySelector("button")) this.#fillList();
    this.searchTarget.value = "";
    this.searchTarget.dispatchEvent(new Event("input", { bubbles: true }));
    for (const row of this.#rows) {
      row.setAttribute(
        "aria-pressed",
        row.dataset.value === this.selectTarget.value,
      );
    }

    // The keyboard would hide half of the list; it comes back with a tap on the search.
    document.activeElement?.blur();
    this.screenTarget.inert = false;
    this.screenTarget.toggleAttribute("data-open", true);
  }

  close() {
    if (!this.screenTarget.hasAttribute("data-open")) return;

    document.activeElement?.blur();
    this.screenTarget.toggleAttribute("data-open", false);
    this.screenTarget.inert = true;
    this.dispatch("closed");
  }

  choose({ currentTarget }) {
    const { value } = currentTarget.dataset;
    if (value !== this.selectTarget.value) {
      this.selectTarget.value = value;
      this.selectTarget.dispatchEvent(new Event("change", { bubbles: true }));
    }
    this.close();
  }

  showChosen() {
    this.buttonTarget.textContent = this.selectTarget.value;
  }

  scrollToTop() {
    this.listTarget.scrollTop = 0;
  }

  // The keyboard's OK closes the keyboard, so that the whole list is seen.
  finishSearch() {
    this.searchTarget.blur();
  }

  // The frequent currencies keep their order, the others go by name.
  #fillList() {
    const names = this.#names(this.localeValue);
    const english = this.#names("en");

    for (const [index, group] of [...this.selectTarget.children].entries()) {
      const currencies = [...group.children].map(({ value, dataset }) => ({
        code: value,
        name: names(value) ?? dataset.name ?? value,
        // Found by the English name as well.
        words: [value, names(value), english(value), dataset.name],
      }));
      if (index > 0) {
        currencies.sort((a, b) =>
          a.name.localeCompare(b.name, this.localeValue),
        );
      }

      const section = this.#copy(this.sectionTarget);
      section.querySelector("h4").textContent = group.label;
      section.append(...currencies.map((currency) => this.#row(currency)));
      this.listTarget.append(section);
    }
  }

  #row({ code, name, words }) {
    const row = this.#copy(this.rowTarget);
    const [codeCell, nameCell] = row.children;
    row.dataset.value = code;
    row.dataset.filterName = words.filter(Boolean).join(" ");
    codeCell.textContent = code;
    nameCell.textContent =
      name.charAt(0).toLocaleUpperCase(this.localeValue) + name.slice(1);
    return row;
  }

  // The browser's own names. It has none for codes outside ISO 4217 and refuses those not of three letters.
  #names(locale) {
    const known = new Intl.DisplayNames(locale, {
      type: "currency",
      fallback: "none",
    });
    return (code) => {
      try {
        return known.of(code);
      } catch {
        return undefined;
      }
    };
  }

  #copy(template) {
    return document.importNode(template.content, true).firstElementChild;
  }

  get #rows() {
    return this.listTarget.querySelectorAll("button");
  }
}
