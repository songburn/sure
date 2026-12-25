// Short movements of what is shown before the server answers.

const DURATION_MS = 180;

export const still = () =>
  window.matchMedia("(prefers-reduced-motion: reduce)").matches;

async function play(element, frames) {
  if (still() || !element?.isConnected) return;

  try {
    await element.animate(frames, {
      duration: DURATION_MS,
      easing: "ease-out",
    }).finished;
  } catch {
    // Taken off the page meanwhile.
  }
}

// Closes a window; one that comes from the bottom edge goes back there.
export async function closeWindow(dialog) {
  if (!dialog?.open) return;

  const sheet = dialog.querySelector('[data-ds--dialog-target="content"]');
  if (sheet && !window.matchMedia("(min-width: 1024px)").matches) {
    await play(sheet, [
      { transform: "none" },
      { transform: "translateY(100%)" },
    ]);
  }
  dialog.close();
}

const flat = { height: "0", opacity: 0, overflow: "clip" };
const full = (element) => ({
  height: `${element.offsetHeight}px`,
  opacity: 1,
  overflow: "clip",
});

export const unfold = (element) => play(element, [flat, full(element)]);
export const fold = (element) => play(element, [full(element), flat]);
