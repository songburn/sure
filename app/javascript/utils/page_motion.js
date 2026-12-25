import { still } from "utils/motion";

// What moves while one page takes the place of another:
// - the marks of the current item of the navigation slide to the tapped one;
// - the page dims while the next one is awaited, and the tiles of that one
//   appear from top to bottom.
//
// Turbo replaces the whole body, for a page seen before even twice: its copy
// first, then the page itself. A movement on its way then goes on in the new
// body from where it was. Nothing here holds a page back.

const SLIDE = { duration: 380, easing: "cubic-bezier(0.4, 0.1, 0.2, 1)" };
const DIM = { duration: 160, easing: "ease-out", fill: "forwards" };
const APPEAR = { duration: 320, easing: "ease-out", fill: "backwards" };
const BETWEEN_TILES_MS = 80;
const MAX_WAIT_MS = 480;
const RISE_PX = 12;
const TALLEST_ROW_PX = 120;
const FLOATING = '.fixed, [class*=":fixed"]';
const DIMMED = 0.35;

let slide = null;
let appearing = null;
let dimming = null;
let shownPath = window.location.pathname;
let lastPlaces = null;
let drawnByBrowser = false;

const elapsed = ({ startedAt }) => performance.now() - startedAt;

// The bottom bar and the one at the side are both in the page, one of them hidden.
function marks() {
  return [
    ...document.querySelectorAll(
      "[data-nav-item][aria-current=page] [data-nav-mark]",
    ),
  ].filter((mark) => mark.getClientRects().length > 0);
}

// Where the marks are seen, halfway through a movement too.
export function navPlaces() {
  return new Map(
    marks().map((mark) => {
      const { left, top } = mark.getBoundingClientRect();
      return [mark.dataset.navMark, { left, top }];
    }),
  );
}

const itemOf = (mark) => mark?.closest("[data-nav-item]").href;

export function slideNavFrom(places) {
  if (still() || places.size === 0) return;

  slide = { places, item: itemOf(marks()[0]), startedAt: performance.now() };
  playSlide();
}

function playSlide() {
  for (const mark of marks()) {
    const from = slide.places.get(mark.dataset.navMark);
    if (!from) continue;

    for (const animation of mark.getAnimations()) animation.cancel();
    const to = mark.getBoundingClientRect();
    const x = from.left - to.left;
    const y = from.top - to.top;
    if (Math.abs(x) < 1 && Math.abs(y) < 1) continue;

    mark.animate(
      [{ transform: `translate(${x}px, ${y}px)` }, { transform: "none" }],
      SLIDE,
    ).currentTime = elapsed(slide);
  }
}

function dim() {
  dimming ??= document
    .getElementById("main")
    ?.animate([{ opacity: 1 }, { opacity: DIMMED }], DIM);
}

function undim() {
  dimming?.cancel();
  dimming = null;
}

function inSight(element) {
  const { width, height, top, bottom } = element.getBoundingClientRect();
  return width > 0 && height > 0 && bottom > 0 && top < window.innerHeight;
}

// Holds tiles and is not one: tall, one under another, with no look of its own.
function isWrapper(element) {
  if (!["div", "turbo-frame"].includes(element.localName)) return false;
  if (element.offsetHeight <= TALLEST_ROW_PX) return false;

  const style = getComputedStyle(element);
  const inRow =
    style.display.endsWith("grid") ||
    (style.display.endsWith("flex") && style.flexDirection.startsWith("row"));
  return (
    !inRow &&
    style.backgroundColor === "rgba(0, 0, 0, 0)" &&
    style.boxShadow === "none" &&
    element.childElementCount > 0
  );
}

function tilesOf(element) {
  return [...element.children]
    .filter(inSight)
    .flatMap((child) => (isWrapper(child) ? tilesOf(child) : [child]));
}

// What floats over the page («+») would be moved by a tile that moves around
// it, and covered by the tiles below, so it appears on its own. Menus and hints
// float too, but are hidden.
function piecesOf(tile) {
  const floats = [...tile.querySelectorAll(FLOATING)].some(inSight);
  if (tile.matches(FLOATING) || !floats) return [tile];
  return [...tile.children].filter(inSight).flatMap(piecesOf);
}

function playAppearing() {
  const main = document.getElementById("main");
  if (!main) return;

  tilesOf(main).forEach((tile, index) => {
    const delay = Math.min(index * BETWEEN_TILES_MS, MAX_WAIT_MS);
    for (const piece of piecesOf(tile)) {
      const from = { opacity: 0 };
      if (!piece.matches(FLOATING)) from.transform = `translateY(${RISE_PX}px)`;
      piece.animate([from, {}], { ...APPEAR, delay }).currentTime =
        elapsed(appearing);
    }
  });
}

// Safari draws the swipe back itself; a second movement after it would blink.
window.addEventListener(
  "popstate",
  ({ hasUAVisualTransition }) => {
    drawnByBrowser = hasUAVisualTransition === true;
  },
  { capture: true },
);

document.addEventListener("turbo:visit", ({ detail: { url, action } }) => {
  if (action !== "restore") drawnByBrowser = false;

  if (still() || drawnByBrowser || new URL(url).pathname === shownPath) {
    undim();
  } else {
    dim();
  }
});

// The page stays: the visit failed, or its address turned out to be a file.
for (const name of ["turbo:reload", "turbo:fetch-request-error"]) {
  document.addEventListener(name, ({ target }) => {
    if (target === document.documentElement) undim();
  });
}

document.addEventListener("turbo:before-render", () => {
  lastPlaces = navPlaces();
});

document.addEventListener("turbo:render", () => {
  undim();

  const item = itemOf(marks()[0]);
  if (slide && slide.item === item && elapsed(slide) < SLIDE.duration) {
    playSlide();
  } else if (lastPlaces) {
    slideNavFrom(lastPlaces);
  }
  lastPlaces = null;

  const path = window.location.pathname;
  if (path !== shownPath) {
    shownPath = path;
    appearing =
      still() || drawnByBrowser ? null : { startedAt: performance.now() };
    if (appearing) playAppearing();
  } else if (
    appearing &&
    elapsed(appearing) < MAX_WAIT_MS + APPEAR.duration
  ) {
    playAppearing();
  }
});

// A redirect changes the address after the page is drawn.
document.addEventListener("turbo:load", () => {
  shownPath = window.location.pathname;
});
