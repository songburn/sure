// The room an iPhone's keyboard takes. Safari tells of it only once the keyboard is on its way, so
// a window that opens together with it is laid out for the height seen the last time. Each phone
// measures its own and keeps it here, apart for either way of holding it. Safari has the last word:
// phone_entry_controller corrects the room as soon as it speaks.

const STORE = "phoneKeyboard";
const MIN_HEIGHT = 150;
// Below this the form does not fit with a row of suggested names, unless the tiles shrink.
const ROOMY_HEIGHT = 450;

const page = () => document.documentElement;

function read() {
  try {
    return JSON.parse(window.localStorage.getItem(STORE)) ?? {};
  } catch {
    return {};
  }
}

function write(heights) {
  try {
    window.localStorage.setItem(STORE, JSON.stringify(heights));
  } catch {
    // Storage is blocked: the window makes room when the keyboard comes.
  }
}

// The page is measured by its root: innerHeight shrinks along with the visual viewport.
export function keyboardHeight() {
  const height = page().clientHeight - window.visualViewport.height;
  return height > MIN_HEIGHT ? Math.round(height) : 0;
}

export const rememberKeyboard = (height) =>
  write({ ...read(), [page().clientWidth]: height });

export const forgetKeyboard = () =>
  write({ ...read(), [page().clientWidth]: undefined });

export function makeRoom(dialog, height) {
  const left = page().clientHeight - height;
  dialog.toggleAttribute("data-keyboard", height > 0);
  dialog.toggleAttribute("data-tight", height > 0 && left < ROOMY_HEIGHT);
  // Left as it was when the keyboard closes: the panel still has to grow from there.
  if (height > 0) dialog.style.setProperty("--keyboard", `${height}px`);
}

// For a window not on the page yet: put there first, it would move to its size before the eyes.
export function expectKeyboard(dialog) {
  const height = read()[page().clientWidth];
  if (!(height > MIN_HEIGHT && height < page().clientHeight)) return;

  dialog.toggleAttribute("data-keyboard-expected", true);
  makeRoom(dialog, height);
}
