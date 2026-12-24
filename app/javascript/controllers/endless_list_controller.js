import { Controller } from "@hotwired/stimulus";
import { rememberDepth } from "utils/list_depth";

// Once somebody scrolls, the next part is asked for this far before the end of the list.
const AHEAD = "0px 0px 800px 0px";
const TIMEOUT_MS = 15000;

// The end of a long list: gives its place to the next part, which brings an end of its own if there
// is more. Until the list is scrolled, it waits to be seen.
export default class extends Controller {
  static targets = ["loading", "failed"];
  static values = { url: String };

  connect() {
    if (document.documentElement.hasAttribute("data-turbo-preview")) return;

    this.scroller = this.element.closest("main");
    this.scroller.addEventListener("scroll", this.#watch, { passive: true });
    window.addEventListener("online", this.#loadFailed);
    this.#watch();
  }

  disconnect() {
    this.observer?.disconnect();
    this.scroller?.removeEventListener("scroll", this.#watch);
    window.removeEventListener("online", this.#loadFailed);
  }

  async load() {
    if (this.loading) return;
    if (this.signedOut) return window.location.reload();

    this.loading = true;
    this.#show({ failed: false });
    const url = this.urlValue;
    const part = await this.#fetch(url);
    this.loading = false;
    if (!this.element.isConnected) return;

    if (url !== this.urlValue) {
      // The page was refreshed meanwhile and ends on another day.
      this.load();
    } else if (part) {
      this.#extend(part);
    } else {
      this.#show({ failed: true });
    }
  }

  #watch = () => {
    const scrolled = this.scroller.scrollTop > 0;
    if (scrolled) {
      this.scroller.removeEventListener("scroll", this.#watch);
    }
    this.observer?.disconnect();
    this.observer = new IntersectionObserver(
      ([{ isIntersecting }]) => {
        if (isIntersecting && this.failedTarget.hidden) this.load();
      },
      { root: this.scroller, rootMargin: scrolled ? AHEAD : "0px" },
    );
    this.observer.observe(this.element);
  };

  #loadFailed = () => {
    if (!this.failedTarget.hidden) this.load();
  };

  async #fetch(url) {
    try {
      const response = await fetch(url, {
        headers: { Accept: "text/html" },
        signal: AbortSignal.timeout(TIMEOUT_MS),
      });
      this.signedOut = response.redirected;
      if (!response.ok || response.redirected) return null;

      const page = new DOMParser().parseFromString(
        await response.text(),
        "text/html",
      );
      return page.querySelector("[data-list-since]");
    } catch {
      return null;
    }
  }

  #extend(part) {
    const shown = (node) => node.id && document.getElementById(node.id);
    const nodes = [...document.importNode(part, true).children].filter(
      (node) => node.id === this.element.id || !shown(node),
    );
    rememberDepth(part.dataset.listSince);
    this.element.replaceWith(...nodes);
    document.dispatchEvent(new CustomEvent("endless-list:extended"));
  }

  #show({ failed }) {
    this.failedTarget.hidden = !failed;
    this.loadingTarget.hidden = failed;
  }
}
