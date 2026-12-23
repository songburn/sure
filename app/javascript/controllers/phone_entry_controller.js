import { Controller } from "@hotwired/stimulus";

const KEYBOARD_MIN_HEIGHT = 150;
// Below this the form does not fit with a row of suggested names, unless the tiles shrink.
const ROOMY_HEIGHT = 450;
const NAMES_DELAY = 200;

// The form of a new operation on a phone; sits on its <dialog>. The category
// select stays the one that holds the choice, the tiles press its options.
export default class extends Controller {
  static targets = ["allCategories", "amount", "date", "day", "name", "names", "nature", "otherDay", "tile", "tiles"];
  static values = { fresh: Boolean, locale: String, namesUrl: String };

  connect() {
    // The page may have been open since yesterday, so "today" is asked of the phone.
    if (this.freshValue) this.dateTarget.value = this.#daysAgo(0);
    this.showDay();
    this.showCategory();

    this.viewport = window.visualViewport;
    this.viewport?.addEventListener("resize", this.#fit);
    this.viewport?.addEventListener("scroll", this.#fit);
    this.#fit();

    // The ready form can be opened more than once, each time for a new operation.
    if (this.freshValue) requestAnimationFrame(() => this.dispatch("opened"));
  }

  disconnect() {
    this.viewport?.removeEventListener("resize", this.#fit);
    this.viewport?.removeEventListener("scroll", this.#fit);
    clearTimeout(this.namesTimer);
  }

  showNature() {
    for (const tiles of this.tilesTargets) {
      tiles.classList.toggle("hidden", tiles.dataset.nature !== this.natureTarget.value);
    }
    this.showCategory();
  }

  pickCategory({ currentTarget }) {
    const { categoryId } = currentTarget.dataset;
    this.#chooseCategory(categoryId === this.#categoryId ? "" : categoryId);
  }

  // Marks the chosen tile. A category without one shows in the select below.
  showCategory() {
    const id = this.#categoryId;
    let onTile = false;
    for (const tile of this.tileTargets) {
      const chosen = id !== "" && tile.dataset.categoryId === id;
      tile.setAttribute("aria-pressed", chosen);
      if (chosen && !tile.parentElement.classList.contains("hidden")) onTile = true;
    }
    this.allCategoriesTarget.classList.toggle("hidden", id === "" || onTile);
  }

  showAllCategories() {
    this.allCategoriesTarget.classList.remove("hidden");
    this.allCategoriesTarget.querySelector('[data-category-select-target="button"]').click();
    this.allCategoriesTarget.scrollIntoView({ block: "start" });
  }

  pickDay({ params: { ago } }) {
    this.dateTarget.value = this.#daysAgo(ago);
    this.dateTarget.dispatchEvent(new Event("change", { bubbles: true }));
  }

  showDay() {
    const { value } = this.dateTarget;
    let near = false;
    for (const day of this.dayTargets) {
      const chosen = value === this.#daysAgo(Number(day.dataset.phoneEntryAgoParam));
      day.setAttribute("aria-pressed", chosen);
      near ||= chosen;
    }

    const other = value !== "" && !near;
    this.otherDayTarget.setAttribute("aria-pressed", other);
    this.otherDayTarget.querySelector("span").textContent = other
      ? new Date(`${value}T12:00`).toLocaleDateString(this.localeValue, { day: "numeric", month: "short" })
      : this.otherDayTarget.dataset.label;
  }

  suggestNames() {
    clearTimeout(this.namesTimer);
    this.namesTimer = setTimeout(() => {
      const query = new URLSearchParams({ q: this.nameTarget.value });
      this.namesTarget.src = `${this.namesUrlValue}?${query}`;
    }, NAMES_DELAY);
  }

  pickName({ params: { name, category } }) {
    this.nameTarget.value = name;
    this.namesTarget.replaceChildren();
    if (category && this.#categoryId === "") this.#chooseCategory(category);
  }

  // The keyboard's OK closes the keyboard; it does not save a half-filled form.
  finishName(event) {
    event.preventDefault();
    clearTimeout(this.namesTimer);
    this.namesTarget.replaceChildren();
    this.nameTarget.blur();
  }

  #chooseCategory(id) {
    this.allCategoriesTarget
      .querySelector(`[data-category-select-target="option"][data-category-id="${CSS.escape(id)}"]`)
      ?.click();
  }

  get #categoryId() {
    return this.allCategoriesTarget.querySelector('[data-category-select-target="hiddenInput"]').value;
  }

  #daysAgo(days) {
    const date = new Date();
    date.setDate(date.getDate() - days);
    const pad = (number) => String(number).padStart(2, "0");
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
  }

  // iOS lays the keyboard over the page without resizing it.
  #fit = () => {
    if (!this.viewport) return;

    const { height, offsetTop } = this.viewport;
    const keyboard = window.innerHeight - height > KEYBOARD_MIN_HEIGHT;
    this.element.toggleAttribute("data-keyboard", keyboard);
    this.element.toggleAttribute("data-tight", keyboard && height < ROOMY_HEIGHT);
    this.element.style.height = keyboard ? `${height}px` : "";
    this.element.style.marginBlock = keyboard ? `${offsetTop}px auto` : "";
  };
}
