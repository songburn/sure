import {
  appear,
  closeWindow,
  disappear,
  drawn,
  growBack,
  pale,
  play,
  still,
} from "utils/motion";
import { timing } from "utils/motion_tokens";
import { brighten, inSight } from "utils/page_motion";
import { keyboardHeight, makeRoom } from "utils/phone_keyboard";

// How the window of an operation on a phone comes, goes and changes its type, see family/DESIGN.md.

const WINDOW = 'dialog[data-controller~="phone-entry"]';
// PhoneEntriesHelper::FIELDS_CLASSES
const COLUMN = ".group\\/entry";
const TYPES = ".segmented-control";
const CHOSEN = "segmented-control__segment--active";
// Not the tap area under it, which stays as it is.
const BUTTON = 'a[data-action~="phone-entry-launcher#open"]';
// The rows every type has. Whatever else a window holds belongs to its type.
const SHARED = [
  TYPES,
  '[data-phone-entry-target~="amount"]',
  '[data-phone-entry-target~="otherDay"]',
  "details",
  "button[type=submit][form]",
];

// Stays by then: its field was given back the focus.
const KEYBOARD_LEAVES_MS = 1000;

const flat = (element) =>
  getComputedStyle(element).display === "contents"
    ? [...element.children].flatMap(flat)
    : [element];

const isSeen = (row) =>
  // The screens that slide over the form wait beside it, invisible.
  inSight(row) && row.checkVisibility({ visibilityProperty: true });

// From top to bottom, the button that saves the last.
export function rowsOf(dialog) {
  const column = dialog.querySelector(COLUMN);
  return [
    ...[...column.children].flatMap(flat),
    // «More» of a recorded operation is a section of the dialog, not one of the fields.
    ...[...dialog.querySelectorAll("details:not(details details)")].filter(
      (section) => !column.contains(section),
    ),
    dialog.querySelector("button[type=submit][form]"),
  ].filter((row) => row && isSeen(row));
}

const kindOf = (row) =>
  SHARED.find((part) => row.matches(part) || row.querySelector(part));

// The way it came, backwards and faster: the rows go from the bottom up, then the page is seen
// again, with its button. `seen` is called as soon as it is.
export function leaveWindow(dialog, seen = () => {}) {
  return closeWindow(dialog, async () => {
    const delay = disappear(rowsOf(dialog));
    brighten(delay);
    const button = document.querySelector(BUTTON);
    if (button) growBack(button, delay);

    const away = [{ opacity: 1 }, { opacity: 0 }];
    const options = { ...timing("dim"), delay, fill: "both" };
    setTimeout(seen, delay);
    await Promise.all([
      play(
        dialog.querySelector('[data-ds--dialog-target="content"]'),
        away,
        options,
      ),
      play(dialog, away, { ...options, pseudoElement: "::backdrop" }),
    ]);
  });
}

// A tap on a type takes the focus from the amount, and Safari holds the page up while its keyboard
// gets ready to leave.
const keyboardLeaves = (dialog) =>
  dialog.hasAttribute("data-keyboard") ? drawn() : null;

// The place of the rows by `key`, on their way too.
const placesOf = (dialog, key) =>
  new Map(rowsOf(dialog).map((row) => [key(row), row.getBoundingClientRect()]));

// The rows that were there move to their new places, the others appear.
function settle(dialog, places, key, after) {
  const fresh = [];
  for (const row of rowsOf(dialog)) {
    const from = places.get(key(row));
    const way = from && from.top - row.getBoundingClientRect().top;
    if (!from) {
      fresh.push(row);
    } else if (Math.abs(way) >= 1) {
      play(
        row,
        [{ transform: `translateY(${way}px)` }, { transform: "none" }],
        timing("change"),
      );
    }
  }
  appear(fresh, { after });
}

// The light plate under the chosen type is the background of its segment, so what slides is a copy
// of it. Its way goes on in the window of another type.
let slide = null;

const plateOf = (types) =>
  types.querySelector("[data-plate]") ?? types.querySelector(`.${CHOSEN}`);

function slidePlate(types, from, { startedAt = null, after } = {}) {
  const segment = types.querySelector(`.${CHOSEN}`);
  types.querySelector("[data-plate]")?.remove();
  const to = segment?.getBoundingClientRect();
  if (still() || !from?.width || !to?.width) return;

  slide = { from, startedAt: startedAt ?? (after ? null : performance.now()) };
  types.classList.add("relative", "isolate");
  const plate = document.createElement("span");
  plate.className = `${CHOSEN} absolute -z-10 rounded-md`;
  plate.toggleAttribute("data-plate", true);
  plate.style.cssText = `left: ${segment.offsetLeft}px; top: ${segment.offsetTop}px; width: ${to.width}px; height: ${to.height}px`;
  types.prepend(plate);

  // The segments would fade theirs in and out in place.
  for (const other of types.querySelectorAll(".segmented-control__segment")) {
    for (const change of other.getAnimations()) {
      if (/^(background|box)/.test(change.transitionProperty)) change.cancel();
    }
  }
  const options = timing("mark");
  const bare = { backgroundColor: "transparent", boxShadow: "none" };
  const animations = [
    segment.animate([bare, bare], options),
    plate.animate(
      [
        { transform: `translateX(${from.left - to.left}px)` },
        { transform: "none" },
      ],
      options,
    ),
  ];
  if (startedAt) {
    for (const animation of animations) {
      animation.currentTime = performance.now() - startedAt;
    }
  } else if (after) {
    const own = slide;
    for (const animation of animations) animation.pause();
    after.then(() => {
      own.startedAt = performance.now();
      for (const animation of animations) animation.play();
    });
  }
  animations[1].finished.then(
    () => plate.remove(),
    () => {},
  );
}

function choose(types, segment) {
  for (const other of types.querySelectorAll(".segmented-control__segment")) {
    other.classList.toggle(CHOSEN, other === segment);
  }
}

// «Expense» and «Income» are one window: `change` puts the fields of the other type into it. The
// segment is chosen already, `before` is the type it was.
export async function changeType(dialog, before, change) {
  if (still() || !dialog.open) return change();

  const types = dialog.querySelector(TYPES);
  const from =
    types.querySelector("[data-plate]") ??
    types.querySelector(`[data-nature="${before}"]`);
  // The tap moves the focus, and Safari holds the page up for that, keyboard or not.
  const after = drawn();
  slidePlate(types, from?.getBoundingClientRect(), { after });
  await after;

  const itself = (row) => row;
  const places = placesOf(dialog, itself);
  change();
  settle(dialog, places, itself);
}

// «Transfer» is a window of its own, asked of the server. The plate leaves on the tap, and what is
// not going to be in the other window pales meanwhile.
let takeBack = null;

document.addEventListener("turbo:click", ({ target: link }) => {
  const types = link.closest(TYPES);
  const dialog = link.closest(WINDOW);
  if (!types || !dialog) return;

  takeBack?.();
  const left = types.querySelector(`.${CHOSEN}`);
  const from = plateOf(types)?.getBoundingClientRect();
  choose(types, link);
  slidePlate(types, from, { after: keyboardLeaves(dialog) });

  const paled = still()
    ? []
    : rowsOf(dialog)
        .filter((row) => !kindOf(row))
        .map(pale);
  takeBack = () => {
    takeBack = null;
    const back = plateOf(types)?.getBoundingClientRect();
    choose(types, left);
    slidePlate(types, back);
    for (const animation of paled) animation.cancel();
  };
});

document.addEventListener("turbo:before-frame-render", (event) => {
  const { target, detail } = event;
  const old = target.querySelector(`:scope > ${WINDOW}[open]`);
  if (target.id !== "modal" || !old) return;

  takeBack = null;
  const next = detail.newFrame.querySelector(WINDOW);
  if (still() || !next) return;

  const places = placesOf(old, kindOf);
  places.delete(undefined);
  // Safari holds the page up as it focuses a field, so that waits until everything is in its place.
  const awaited = next.querySelector("[autofocus]");
  if (awaited) standIn(awaited);
  const after = keyboardLeaves(old);
  const { render } = detail;
  detail.render = (...frames) => {
    // Put on the page without it, the window would make its way there from the whole screen.
    if (old.hasAttribute("data-keyboard")) makeRoom(next, keyboardHeight());
    render(...frames);
    // Stimulus opens the window in a microtask of its own, before this one.
    queueMicrotask(() => {
      const dialog = target.querySelector(`${WINDOW}[open]`);
      if (!dialog) return;

      settle(dialog, places, kindOf, after);
      const types = dialog.querySelector(TYPES);
      const { from, startedAt } = slide ?? {};
      if (slide && !startedAt) {
        slidePlate(types, from, { after });
      } else if (performance.now() - startedAt < timing("mark").duration) {
        slidePlate(types, from, { startedAt });
      }
      if (awaited) focusLater(dialog);
    });
  };
});

// Something has to have the focus in a window that opens, or its first button would get it, frame and all.
function standIn(field) {
  field.removeAttribute("autofocus");
  const column = field.closest(COLUMN);
  column.autofocus = true;
  column.tabIndex = -1;
  column.classList.add("outline-none");
}

async function focusLater(dialog) {
  const focused = document.activeElement;
  if (dialog.hasAttribute("data-keyboard")) {
    // The window takes its room as soon as Safari says that it is gone.
    await new Promise((resolve) => {
      window.visualViewport.addEventListener("resize", resolve, { once: true });
      setTimeout(resolve, KEYBOARD_LEAVES_MS);
    });
    await drawn();
  }
  await Promise.allSettled(
    dialog
      .getAnimations({ subtree: true })
      .filter(
        ({ effect }) =>
          effect.getTiming().iterations !== Number.POSITIVE_INFINITY,
      )
      .map(({ finished }) => finished),
  );
  // Unless the user was quicker.
  if (dialog.open && document.activeElement === focused) {
    dialog.querySelector('[data-phone-entry-target~="amount"]').focus();
  }
}

// The other window did not come: connection_errors.js says so, and this one stays.
document.addEventListener("turbo:fetch-request-error", ({ target }) => {
  if (target.id === "modal") takeBack?.();
});
document.addEventListener(
  "turbo:before-fetch-response",
  ({ target, detail }) => {
    if (target.id !== "modal") return;

    const { succeeded, redirected } = detail.fetchResponse;
    if (!succeeded || redirected) takeBack?.();
  },
  { capture: true },
);

// A transfer is saved by the server, and the answer sends to the page anew. It waits for the window
// to go: Turbo takes the window off the page as soon as the new one is there.
let leaving = null;

document.addEventListener("turbo:submit-end", ({ target, detail }) => {
  if (target.id !== "phone_transfer_form" || !detail.success) return;

  leaving = leaveWindow(target.closest("dialog"));
});

document.addEventListener("turbo:before-stream-render", ({ detail }) => {
  if (!leaving) return;

  const { render } = detail;
  const gone = leaving;
  leaving = null;
  detail.render = async (stream) => {
    await gone;
    return render(stream);
  };
});
