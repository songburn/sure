import { milliseconds, timing, token } from "utils/motion_tokens";

// The movements of the app. Which one goes with what is in family/DESIGN.md.

// The last tile of a long page does not keep the eyes waiting.
const TILES_IN_TURN = 6;
// A page in the background draws no frames.
const LONGEST_FRAME_MS = 250;
const PALE = 0.35;

export const still = () =>
  window.matchMedia("(prefers-reduced-motion: reduce)").matches;

// When the page has been drawn as it is now. Safari holds it up while the keyboard gets ready to come
// or to leave, and a movement started before that would be half over once it is seen.
export function drawn() {
  return new Promise((resolve) => {
    setTimeout(resolve, LONGEST_FRAME_MS);
    requestAnimationFrame(() => requestAnimationFrame(resolve));
  });
}

export async function play(element, frames, options) {
  if (still() || !element?.isConnected) return;

  try {
    await element.animate(frames, { ...timing("window"), ...options }).finished;
  } catch {
    // Taken off the page meanwhile.
  }
}

export const pale = (element) =>
  element.animate(
    [{ opacity: getComputedStyle(element).opacity }, { opacity: PALE }],
    { ...timing("dim"), fill: "forwards" },
  );

export const brightenUp = (element, delay = 0) =>
  element.animate([{ opacity: PALE }, { opacity: 1 }], {
    ...timing("dim"),
    delay,
    fill: "backwards",
  });

// A window that comes from the bottom edge goes back there.
async function slideDown(dialog) {
  const sheet = dialog.querySelector('[data-ds--dialog-target="content"]');
  if (!sheet || window.matchMedia("(min-width: 1024px)").matches) return;

  // Past the edge of the screen, however little of it the sheet takes over a keyboard.
  const way =
    document.documentElement.clientHeight - sheet.getBoundingClientRect().top;
  await Promise.all([
    play(sheet, [{ transform: "none" }, { transform: `translateY(${way}px)` }]),
    play(dialog, [{ opacity: 1 }, { opacity: 0 }], {
      pseudoElement: "::backdrop",
    }),
  ]);
}

// Closes a window. The keyboard leaves along with it, and data-closing says that nothing is to make
// room for that any more.
export async function closeWindow(dialog, goAway = slideDown) {
  if (!dialog?.open || dialog.hasAttribute("data-closing")) return;

  dialog.toggleAttribute("data-closing", true);
  if (dialog.contains(document.activeElement)) {
    document.activeElement.blur();
    if (!still()) await drawn();
  }

  if (!still()) await goAway(dialog);
  dialog.close();
  dialog.removeAttribute("data-closing");
}

const flat = { height: "0", opacity: 0, overflow: "clip" };
const full = (element) => ({
  height: `${element.offsetHeight}px`,
  opacity: 1,
  overflow: "clip",
});

export const unfold = (element) => play(element, [flat, full(element)]);
export const fold = (element) => play(element, [full(element), flat]);

// The tiles of what has just opened appear one after another, from top to bottom. `pieces` divides
// a tile that cannot move as a whole; `elapsed` is for a page drawn anew halfway through; `after` is
// what they wait for, unseen.
export function appear(
  tiles,
  { pieces = (tile) => [tile], stays = () => false, elapsed = 0, after } = {},
) {
  const { duration, easing } = timing("appear");
  const step = milliseconds("--transition-delay-appear");
  const rise = `translateY(${token("--motion-appear-rise")})`;

  tiles.forEach((tile, index) => {
    const delay = Math.min(index, TILES_IN_TURN) * step;
    for (const piece of pieces(tile)) {
      const from = { opacity: 0 };
      if (!stays(piece)) from.transform = rise;
      const animation = piece.animate([from, {}], {
        duration,
        easing,
        delay,
        fill: "backwards",
      });
      // Set to zero, it would count from the last frame drawn, long ago if the page was held up.
      if (elapsed > 0) animation.currentTime = elapsed;
      if (after) {
        animation.pause();
        after.then(() => animation.play());
      }
    }
  });
}

export const appearingLasts = () =>
  TILES_IN_TURN * milliseconds("--transition-delay-appear") +
  timing("appear").duration;

// They go the way they came, the last one first and in less time. Returns when the window is all but
// empty: with the first one, the last to go, on its way.
export function disappear(rows) {
  const step = milliseconds("--transition-delay-leave");
  const away = {
    opacity: 0,
    transform: `translateY(${token("--motion-appear-rise")})`,
  };
  const delayOf = (index) => Math.min(index, TILES_IN_TURN) * step;

  const { duration, easing } = timing("leave");
  [...rows].reverse().forEach((row, index) => {
    row.animate([{}, away], {
      duration,
      easing,
      delay: delayOf(index),
      fill: "forwards",
    });
  });
  return delayOf(rows.length - 1) + duration / 2;
}

// The main button of a screen lets go of the finger: grown to the full, however short the tap was,
// it shrinks to nothing. It stays so until the animation is cancelled.
export function shrinkAway(button) {
  const { scale } = getComputedStyle(button);
  return button.animate(
    [
      { scale: scale === "none" ? 1 : scale },
      { scale: token("--motion-press-scale"), offset: 0.3 },
      { scale: 0 },
    ],
    { ...timing("press"), fill: "forwards" },
  );
}

// And comes back from nothing the same way.
export function growBack(button, delay = 0) {
  button.animate(
    [
      { scale: 0 },
      { scale: token("--motion-press-scale"), offset: 0.7 },
      { scale: 1 },
    ],
    { ...timing("press"), delay, fill: "backwards" },
  );
}
