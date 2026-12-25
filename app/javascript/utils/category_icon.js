// Shows in a row the icon of a category taken from its badge in a menu, the way DS::PlainIcon
// draws it: the size of the row's own icon, the colour and the shift of the picked one.
const getIconShift = (badge) =>
  badge.parentElement.style.getPropertyValue("--icon-shift");

export function paintCategoryIcon(place, badge) {
  const picked = badge.querySelector("svg");
  if (!picked) return;

  const copy = picked.cloneNode(true);
  copy.setAttribute(
    "class",
    place.querySelector("svg")?.getAttribute("class") ?? "",
  );
  copy.style.translate = getIconShift(badge);
  place.replaceChildren(copy);
  place.style.color = badge.style.color;
}
