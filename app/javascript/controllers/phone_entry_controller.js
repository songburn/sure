import { Controller } from "@hotwired/stimulus";
import { paintCategoryIcon } from "utils/category_icon";
import { closeWindow } from "utils/motion";
import { changeType, leaveWindow } from "utils/phone_entry_motion";
import {
  forgetKeyboard,
  keyboardHeight,
  makeRoom,
  rememberKeyboard,
} from "utils/phone_keyboard";

// None by then: another one is connected to the phone.
const KEYBOARD_WAIT_MS = 1000;
const NAMES_DELAY = 200;
const TILES_IN_ROW = 4;

// The amount and the day of a new operation whose window has just given way to that of another type:
// «Transfer» is a page of its own.
let handedOver = null;

// The window of an operation on a phone, a new one or a recorded one; sits on its <dialog>. The
// category select on the screen of all categories holds the choice, the tiles press its options.
// A transfer has no categories.
//
// A recorded operation has the same fields, but nothing to submit: there each field saves itself,
// the type and the category from here.
export default class extends Controller {
  static targets = [
    "allCategories",
    "amount",
    "date",
    "day",
    "name",
    "names",
    "nature",
    "otherDay",
    "spareTile",
    "tile",
    "tiles",
  ];
  static values = {
    day: String,
    fresh: Boolean,
    locale: String,
    namesUrl: String,
    recorded: Boolean,
  };

  connect() {
    // The page may have been open since yesterday, so "today" is asked of the phone.
    if (this.freshValue) {
      this.dateTarget.value = this.dayValue || this.#daysAgo(0);
    }
    if (this.freshValue && handedOver) this.#takeOver(handedOver);
    this.showDay();
    this.showCategory();

    this.viewport = window.visualViewport;
    this.viewport?.addEventListener("resize", this.#fit);
    this.viewport?.addEventListener("scroll", this.#fit);
    this.#fit();
    if (this.#keyboardExpected) {
      this.keyboardTimer = setTimeout(this.#giveUpKeyboard, KEYBOARD_WAIT_MS);
    }
    this.element.addEventListener("phone-entry:filled", this.#filled);

    // The ready form can be opened more than once, each time for a new operation.
    if (this.freshValue) requestAnimationFrame(() => this.dispatch("opened"));
  }

  disconnect() {
    this.viewport?.removeEventListener("resize", this.#fit);
    this.viewport?.removeEventListener("scroll", this.#fit);
    this.element.removeEventListener("phone-entry:filled", this.#filled);
    this.#paintPage(false);
    clearTimeout(this.namesTimer);
    clearTimeout(this.keyboardTimer);
    this.#handOver();
  }

  // A recorded operation slid in from the list, and slides back.
  close() {
    if (this.recordedValue) closeWindow(this.element);
    else leaveWindow(this.element);
  }

  // Back from another screen with no amount yet: it is what comes next.
  askAmount() {
    if (this.amountTarget.value === "") this.amountTarget.focus();
  }

  showNature() {
    const nature = this.natureTarget.value;
    const shown = this.tilesTargets.find(
      (tiles) => !tiles.classList.contains("hidden"),
    )?.dataset.nature;
    // Perhaps a moment later, and the type may be another one by then.
    const show = () => {
      for (const tiles of this.tilesTargets) {
        tiles.classList.toggle(
          "hidden",
          tiles.dataset.nature !== this.natureTarget.value,
        );
      }
      this.showCategory();
    };
    if (shown === nature) show();
    else changeType(this.element, shown, show);
    if (this.recordedValue) this.natureTarget.form.requestSubmit();
  }

  // A second tap takes the choice back, but not in a recorded operation: a stray one would be saved.
  pickCategory({ currentTarget }) {
    const { categoryId } = currentTarget.dataset;
    const chosen = categoryId === this.#categoryId;
    if (chosen && this.recordedValue) return;

    this.#chooseCategory(chosen ? "" : categoryId);
  }

  // Marks the chosen tile. A category without one gets the spare tile beside "All".
  showCategory() {
    if (!this.hasAllCategoriesTarget) return;

    const id = this.#categoryId;
    for (const tile of this.tileTargets) {
      tile.setAttribute(
        "aria-pressed",
        id !== "" && tile.dataset.categoryId === id,
      );
    }

    for (const spare of this.spareTileTargets) {
      const frequent = this.tileTargets.filter(
        (tile) => tile.parentElement === spare.parentElement,
      );
      const needed =
        id !== "" && !frequent.some((tile) => tile.dataset.categoryId === id);
      const rowIsFull = (frequent.length + 1) % TILES_IN_ROW === 0;

      spare.classList.toggle("hidden", !needed);
      frequent.at(-1)?.classList.toggle("hidden", needed && rowIsFull);
      if (needed) this.#dressTile(spare, this.#option(id));
    }
  }

  // A choice comes from the select's hidden field; its search field changes too.
  categoryChosen({ target }) {
    if (!target.matches('[data-category-select-target="hiddenInput"]')) return;

    this.showCategory();
    this.hideAllCategories();
    if (this.recordedValue) target.form.requestSubmit();
  }

  showAllCategories() {
    const screen = this.allCategoriesTarget;
    const search = screen.querySelector(
      '[data-category-select-target="search"]',
    );
    search.value = "";
    search.dispatchEvent(new Event("input", { bubbles: true }));

    // The keyboard would hide half of the list; it comes back with a tap on the search.
    document.activeElement?.blur();
    screen.inert = false;
    screen.toggleAttribute("data-open", true);

    // By hand: scrollIntoView would also drag the form aside after the screen that is still sliding in.
    const list = screen.querySelector('[data-category-select-target="list"]');
    const option = this.#option(this.#categoryId);
    if (option)
      list.scrollTop =
        option.offsetTop -
        list.offsetTop -
        (list.clientHeight - option.offsetHeight) / 2;
  }

  // Searched through halfway down, the list would keep its place and hide the first matches.
  showFirstMatches({ target }) {
    if (!target.matches('[data-category-select-target="search"]')) return;

    this.allCategoriesTarget.querySelector(
      '[data-category-select-target="list"]',
    ).scrollTop = 0;
  }

  hideAllCategories() {
    const screen = this.allCategoriesTarget;
    if (!screen.hasAttribute("data-open")) return;

    document.activeElement?.blur();
    screen.toggleAttribute("data-open", false);
    screen.inert = true;
  }

  pickDay({ params: { ago } }) {
    this.dateTarget.value = this.#daysAgo(ago);
    this.dateTarget.dispatchEvent(new Event("change", { bubbles: true }));
  }

  showDay() {
    const { value } = this.dateTarget;
    let near = false;
    for (const day of this.dayTargets) {
      const chosen =
        value === this.#daysAgo(Number(day.dataset.phoneEntryAgoParam));
      day.setAttribute("aria-pressed", chosen);
      near ||= chosen;
    }

    const other = value !== "" && !near;
    const thisYear = value.startsWith(`${new Date().getFullYear()}-`);
    this.otherDayTarget.setAttribute("aria-pressed", other);
    this.otherDayTarget.querySelector("span").textContent = other
      ? new Date(`${value}T12:00`).toLocaleDateString(this.localeValue, {
          day: "numeric",
          month: "short",
          ...(!thisYear && { year: "numeric" }),
        })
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
    // A recorded operation saves its name on this.
    this.nameTarget.dispatchEvent(new Event("change", { bubbles: true }));
    this.namesTarget.replaceChildren();
    if (!category || this.#categoryId !== "") return;

    // Not among the few the form came with: chosen as soon as the others are there.
    if (this.#option(category)) this.#chooseCategory(category);
    else this.awaitedCategory = category;
  }

  // The keyboard's OK closes the keyboard; it does not save a half-filled form.
  finishName(event) {
    event.preventDefault();
    clearTimeout(this.namesTimer);
    this.namesTarget.replaceChildren();
    this.nameTarget.blur();
  }

  // A tap on a button leaves the field focused on an iPhone, and a field saves itself once left.
  leave() {
    document.activeElement?.blur();
  }

  // Under an open keyboard the list of a select would not fit. The button of the select may have the
  // focus itself, and losing it closes the list.
  leaveForList({ target }) {
    const button = target.closest('[aria-haspopup="listbox"]');
    if (button && button !== document.activeElement) this.leave();
  }

  // The same in the search, where the select would create a category called by the letters typed.
  finishSearch(event) {
    if (!event.target.matches('[data-category-select-target="search"]')) return;

    event.preventDefault();
    event.stopPropagation();
    event.target.blur();
  }

  // All the categories have arrived, in the order of spending and not searched through yet.
  #filled = () => {
    this.natureTarget.dispatchEvent(
      new CustomEvent("transaction-type-tabs:changed", {
        bubbles: true,
        detail: { nature: this.natureTarget.value },
      }),
    );
    this.allCategoriesTarget
      .querySelector('[data-category-select-target="search"]')
      .dispatchEvent(new Event("input", { bubbles: true }));

    // A new option answers to a press only after Stimulus has noticed it.
    setTimeout(() => {
      if (this.awaitedCategory && this.#categoryId === "") {
        this.#chooseCategory(this.awaitedCategory);
      }
      this.awaitedCategory = null;
    });
  };

  // Taken off the page while still open, it was not closed but replaced. The window that comes in its
  // place connects in the same batch of changes, see dialog_controller.
  #handOver() {
    if (this.recordedValue || !this.element.open || this.element.isConnected)
      return;

    // Read as it would be sent: a sum is worked out, and its decimal sign is a dot.
    const { form, name } = this.amountTarget;
    handedOver = {
      amount: new FormData(form).get(name),
      date: this.dateTarget.value,
    };
    queueMicrotask(() => {
      handedOver = null;
    });
  }

  #takeOver({ amount, date }) {
    this.amountTarget.value = amount;
    this.dateTarget.value = date;
  }

  #chooseCategory(id) {
    this.#option(id)?.click();
  }

  #option(id) {
    return this.allCategoriesTarget.querySelector(
      `[data-category-select-target="option"][data-category-id="${CSS.escape(id)}"]`,
    );
  }

  // Gives a tile the name, the icon and the colour of an option of the select.
  #dressTile(tile, option) {
    if (!option) return;

    const [icon, label] = tile.children;
    const badge = option.querySelector(
      "[data-category-select-badge] span[style]",
    );
    tile.dataset.categoryId = option.dataset.categoryId;
    tile.setAttribute("aria-pressed", true);
    label.textContent = option.dataset.categoryName;
    if (!badge) return;

    paintCategoryIcon(icon, badge);
    // Not the badge's own colour, which would be lost on the fill of a chosen tile.
    icon.style.color = "var(--tint-ink)";
    tile.style.cssText = option.style.cssText;
  }

  get #categoryId() {
    return this.allCategoriesTarget.querySelector(
      '[data-category-select-target="hiddenInput"]',
    ).value;
  }

  #daysAgo(days) {
    const date = new Date();
    date.setDate(date.getDate() - days);
    const pad = (number) => String(number).padStart(2, "0");
    return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`;
  }

  // For a field at the bottom iOS moves the view past the end of the page, where no window reaches.
  #paintPage(painted) {
    document.documentElement.style.backgroundColor = painted
      ? "var(--color-container)"
      : "";
  }

  get #keyboardExpected() {
    return this.element.hasAttribute("data-keyboard-expected");
  }

  // iOS lays the keyboard over the page without resizing it.
  #fit = (event) => {
    if (!this.viewport || this.element.hasAttribute("data-closing")) return;

    const height = keyboardHeight();
    // The room is there already, see expectKeyboard.
    if (height === 0 && this.#keyboardExpected) return;

    if (height > 0) this.#meetKeyboard(height, event?.type);
    makeRoom(this.element, height);
    this.element.style.marginBlock =
      height > 0 ? `${this.viewport.offsetTop}px auto` : "";
    this.#paintPage(height > 0);
  };

  // The window opens with the keyboard of the amount; that of the letters has another height.
  #meetKeyboard(height, eventType) {
    clearTimeout(this.keyboardTimer);
    this.element.removeAttribute("data-keyboard-expected");
    if (
      eventType === "resize" &&
      document.activeElement === this.amountTarget
    ) {
      rememberKeyboard(height);
    }
  }

  #giveUpKeyboard = () => {
    this.element.removeAttribute("data-keyboard-expected");
    forgetKeyboard();
    this.#fit();
  };
}
