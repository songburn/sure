// The heavy part of the form of a new operation on a phone: all the categories and the fields under
// «More». A page comes without it; it is taken from the full form once, after the page is shown, and
// kept while the app is open. Its version says when it has to be asked for again.

const CATEGORY_LIST = '[data-category-select-target="list"]';
const OPTION = '[data-category-select-target="option"]';
const PARENTS = '[data-category-select-target="parentPicker"]';
const PART = "[data-phone-entry-part][data-phone-entry-deferred]";

let rest = null;
let loading = null;

export const restIsReady = (version) => rest?.version === version;

export function loadRest(url, version) {
  if (restIsReady(version)) return Promise.resolve(true);
  if (loading?.version === version) return loading.promise;

  const promise = request(url)
    .then((form) => {
      if (form) rest = { version, form };
      return Boolean(form);
    })
    .catch(() => false)
    .finally(() => {
      if (loading?.promise === promise) loading = null;
    });
  loading = { version, promise };
  return promise;
}

async function request(url) {
  const response = await fetch(url, {
    headers: { Accept: "text/html", "Turbo-Frame": "modal" },
  });
  if (!response.ok || response.redirected) return null;

  const page = new DOMParser().parseFromString(
    await response.text(),
    "text/html",
  );
  return page.querySelector('dialog[data-controller~="phone-entry"]');
}

// Puts it into a form, open or still in its template. What was chosen meanwhile stays.
export function fillForm(dialog) {
  if (!rest || !dialog.hasAttribute("data-phone-entry-deferred")) return;

  const part = (selector) =>
    document.importNode(rest.form.querySelector(selector), true);
  const list = dialog.querySelector(CATEGORY_LIST);
  const known = new Map(
    [...list.querySelectorAll(OPTION)].map((option) => [
      option.dataset.categoryId,
      option,
    ]),
  );
  const rows = [...part(CATEGORY_LIST).children].map((row) => {
    const kept = row.matches(OPTION) && known.get(row.dataset.categoryId);
    if (kept) known.delete(row.dataset.categoryId);
    return kept || row;
  });
  // Left are those created since.
  list.replaceChildren(rows[0], ...known.values(), ...rows.slice(1));

  dialog.querySelector(PARENTS).replaceWith(part(PARENTS));
  for (const put of dialog.querySelectorAll(PART)) {
    const name = `[data-phone-entry-part="${put.dataset.phoneEntryPart}"]`;
    put.replaceChildren(...part(name).childNodes);
  }
  dialog.querySelector('[data-phone-entry-target="loading"]').remove();
  dialog.removeAttribute("data-phone-entry-deferred");
  dialog.dispatchEvent(new CustomEvent("phone-entry:filled"));
}
