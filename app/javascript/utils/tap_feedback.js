import { Turbo } from "@hotwired/turbo-rails";
import { navPlaces, slideNavFrom } from "utils/page_motion";

// Shows at once that a tap was taken, before the server answers:
// - the tapped item of the navigation becomes the current one;
// - a tapped link carries data-waiting until its page or frame arrives;
// - the bar at the top starts early.
// The looks are in _htmldoc.html.erb, _nav_item.html.erb and the rows of lists.

Turbo.config.drive.progressBarDelay = 200;

// Without a touch listener on the page, Safari on iOS leaves :active out.
document.addEventListener("touchstart", () => {}, { passive: true });

const TAP_TO_REQUEST_MS = 500;
let tapped = null;
let waiting = null;

function stopWaiting(root = document) {
  for (const link of root.querySelectorAll("a[data-waiting]")) {
    link.removeAttribute("data-waiting");
  }
  if (root === document) waiting = null;
}

// Turbo asks for a frame while this event is still on its way up, hence capture.
document.addEventListener(
  "turbo:click",
  ({ target }) => {
    tapped = { link: target, at: performance.now() };
  },
  { capture: true },
);

document.addEventListener(
  "turbo:before-fetch-request",
  ({ target, detail }) => {
    if (!tapped || detail.fetchOptions.headers["X-Sec-Purpose"]) return;

    const { link, at } = tapped;
    tapped = null;
    if (performance.now() - at > TAP_TO_REQUEST_MS) return;

    stopWaiting();
    // The navigation has its own way of showing it, below.
    if (link.hasAttribute("data-nav-item")) return;

    link.setAttribute("data-waiting", "");
    waiting = target;
  },
);

// A page takes the mark away with itself, see turbo:before-render.
for (const name of [
  "turbo:before-fetch-response",
  "turbo:fetch-request-error",
]) {
  document.addEventListener(name, ({ target }) => {
    if (target === waiting && target !== document.documentElement) {
      stopWaiting();
    }
  });
}

// aria-current is what the navigation is drawn by. Where it was is remembered,
// for a visit that goes elsewhere and for the copy of this page Turbo keeps for
// Back, which is made while the next page is already on its way.
function restoreNav(root) {
  const taken = root.querySelectorAll("[data-nav-taken]");
  if (taken.length === 0) return;

  for (const item of taken) {
    item.removeAttribute("data-nav-taken");
    item.removeAttribute("aria-current");
  }
  for (const item of root.querySelectorAll("[data-nav-left]")) {
    item.removeAttribute("data-nav-left");
    item.setAttribute("aria-current", "page");
  }
}

document.addEventListener("turbo:visit", ({ detail: { url } }) => {
  const places = navPlaces();
  restoreNav(document);

  const items = [...document.querySelectorAll("[data-nav-item]")];
  const next = items.filter((item) => item.href === url);
  if (next.length === 0) return;

  for (const item of items) {
    const current = item.hasAttribute("aria-current");
    if (next.includes(item) && !current) {
      item.setAttribute("aria-current", "page");
      item.setAttribute("data-nav-taken", "");
    } else if (current && !next.includes(item)) {
      item.removeAttribute("aria-current");
      item.setAttribute("data-nav-left", "");
    }
  }
  slideNavFrom(places);
});

document.addEventListener("turbo:before-render", ({ detail: { newBody } }) => {
  restoreNav(newBody);
  stopWaiting(newBody);
});
