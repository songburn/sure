// How long a movement lasts and how it goes, by its kind. The values are the design tokens
// (design/tokens/sure.tokens.json), the same ones the classes `duration-*` and `ease-*` use.
//
// The names are written out: Tailwind keeps only the variables it finds in the sources.
const TIMINGS = {
  press: ["--transition-duration-press", "--ease-window"],
  window: ["--transition-duration-window", "--ease-window"],
  change: ["--transition-duration-change", "--ease-window"],
  dim: ["--transition-duration-dim", "--ease-appear"],
  appear: ["--transition-duration-appear", "--ease-appear"],
  leave: ["--transition-duration-leave", "--ease-appear"],
  mark: ["--transition-duration-mark", "--ease-mark"],
};

export function token(name) {
  const value = getComputedStyle(document.documentElement)
    .getPropertyValue(name)
    .trim();
  if (value === "") console.error(`No design token ${name}`);
  return value;
}

// The minified styles say .2s for 200ms.
export function milliseconds(name) {
  const value = token(name);
  return (Number.parseFloat(value) || 0) * (value.endsWith("ms") ? 1 : 1000);
}

export function timing(kind) {
  const [duration, easing] = TIMINGS[kind];
  return {
    duration: milliseconds(duration),
    easing: token(easing) || "linear",
  };
}
