// How far the list of operations has been scrolled, by page. A refresh of the page, or coming back
// to it, asks for the same days again: with only the first of them the list would collapse under the
// finger.

const HEADER = "X-List-Since";
const depths = new Map();

export const rememberDepth = (day) => depths.set(window.location.href, day);

export function depthHeaders() {
  const day = depths.get(window.location.href);
  return day ? { [HEADER]: day } : {};
}

document.addEventListener(
  "turbo:before-fetch-request",
  ({ target, detail }) => {
    if (target !== document.documentElement) return;

    const { href } = detail.url;
    if (window.Turbo.navigator.currentVisit?.action === "advance") {
      depths.delete(href);
    } else if (depths.has(href)) {
      detail.fetchOptions.headers[HEADER] = depths.get(href);
    }
  },
);

// A page opened anew starts from the top, also one opened in the frame of the list.
document.addEventListener("turbo:visit", ({ detail: { url, action } }) => {
  if (action === "advance") depths.delete(url);
});
