import { still } from "utils/motion";

// What moves while one page takes the place of another:
// - the marks of the current item of the navigation slide to the tapped one;
// - the page dims while the next one is awaited, and that one fades in.
//
// Turbo replaces the whole body, for a page seen before even twice: its copy
// first, then the page itself. A movement on its way then goes on in the new
// body from where it was. Nothing here holds a page back.

const SLIDE = { duration: 380, easing: "cubic-bezier(0.4, 0.1, 0.2, 1)" };
const DIM = { duration: 160, easing: "ease-out", fill: "forwards" };
const FADE_IN = { duration: 260, easing: "ease-out" };
const DIMMED = 0.35;

let slide = null;
let fade = null;
let dimming = null;
let shownPath = window.location.pathname;
let lastPlaces = null;
let drawnByBrowser = false;

const elapsed = ({ startedAt }) => performance.now() - startedAt;
const under = ({ startedAt }, { duration }) =>
  performance.now() - startedAt < duration;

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

function playFade() {
  const main = document.getElementById("main");
  if (!main) return;

  main.animate([{ opacity: 0 }, { opacity: 1 }], FADE_IN).currentTime =
    elapsed(fade);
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
  if (slide && under(slide, SLIDE) && slide.item === item) {
    playSlide();
  } else if (lastPlaces) {
    slideNavFrom(lastPlaces);
  }
  lastPlaces = null;

  const path = window.location.pathname;
  if (path !== shownPath) {
    shownPath = path;
    fade = still() || drawnByBrowser ? null : { startedAt: performance.now() };
    if (fade) playFade();
  } else if (fade && under(fade, FADE_IN)) {
    playFade();
  }
});

// A redirect changes the address after the page is drawn.
document.addEventListener("turbo:load", () => {
  shownPath = window.location.pathname;
});
