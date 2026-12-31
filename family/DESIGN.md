# How the app looks and moves

What the owner has settled, so that it need not be said again. Read it before touching anything one
sees; when something new is approved, add it here. The general rules of Sure's design system are in
[design-system.md](../docs/llm-guides/design-system.md).

## Tokens

Colours, shadows, radii and movements are tokens in
[`sure.tokens.json`](../design/tokens/sure.tokens.json). After a change there run
`npm run tokens:build` and `node mobile/tool/generate_sure_tokens.mjs`, and commit the generated files
along with it. Need a value that is not there? Look for the token whose *role* fits; add one only for a
new role.

## Movement

Pick the row by what happens, not by the number.

| What happens | How it moves | Tokens (classes) | In code |
| --- | --- | --- | --- |
| A page, or a window opened by a button of its own, comes | its tiles fade in and rise 12px one after another, top to bottom | `appear` | `appear` in [`motion.js`](../app/javascript/utils/motion.js) |
| The next page or window is awaited | what is shown pales | `dim` | `dim` in [`page_motion.js`](../app/javascript/utils/page_motion.js) |
| The main button of a screen («+») is pressed | grows under the finger; if it opens a window, shrinks to nothing | `press`, `motion-press-scale` | `shared/_floating_add`, `shrinkAway` |
| Any other button or row is pressed | pales | none | the rule on `<body>` in `_htmldoc` |
| An item of a list opens as a window; a screen comes over a form | slides in, and back out the same way | `window` (`duration-window ease-window`) | `starting:` classes, `phone_entries/_screen` |
| A window opened by a button of its own closes | the way it came, backwards and in less time: its rows go from the bottom up, then the page brightens and the button grows back from nothing | `leave`, `dim`, `press` | `leaveWindow` in [`phone_entry_motion.js`](../app/javascript/utils/phone_entry_motion.js); «×» is `phone_close_button` |
| A window opened from a list closes | slides down off the screen, together with the keyboard | `window` | `closeWindow`; for a `DS::Dialog` the controller `sliding-window` |
| The type of an operation changes («Expense», «Income», «Transfer») | the plate slides to the tapped type; the fields both types have move to their places, the others appear | `mark`, `change`, `appear` | `changeType` and the listeners in `phone_entry_motion.js` |
| The keyboard comes or goes | the rows make room in step, nothing jumps | `keyboard` (`duration-keyboard ease-keyboard`) | `PhoneEntriesHelper::MOTION` |
| Something small changes in its place | a transition | `change` (`duration-change`) | |
| The mark of the current tab moves | slides to the new one | `mark` | `slideNavFrom` |

- Nothing appears, disappears or changes its place at once.
- A script takes its timing from `timing("…")` of
  [`motion_tokens.js`](../app/javascript/utils/motion_tokens.js), a view from the classes.
  `test/lib/motion_tokens_test.rb` fails on a number written by hand in the files it lists: add new
  ones to the list.
- Whoever asked for less motion gets none: `motion-safe:` in classes, `still()` in scripts.
- Upstream's own views keep their `duration-150` and the like, or every merge would conflict.

### On an iPhone

- The keyboard comes only for a field focused within the tap, so a window with a field is made in
  the browser, not asked of the server.
- Any change of focus holds the page up, a tap on a button too. A movement that covers for the wait
  starts before it, when the finger lets go; one that follows starts after `drawn()`, or it would be
  half over once it is seen.
- A tap goes to what is under the finger 40–60 ms after it was lifted, later still at times. A button that
  shrinks away by then leaves its place to an unseen tap area (`tap_area_data` of `shared/_floating_add`),
  or the tap falls through to the list behind it.
- A field that is to get the focus while things move gets it after they have stopped: `standIn` and
  `focusLater` in `phone_entry_motion.js`.
- The height of the keyboard differs between phones. Each one remembers its own
  ([`phone_keyboard.js`](../app/javascript/utils/phone_keyboard.js)), so that a window opens with the
  room ready. Never write a height down.

## Look

- Icons of categories, accounts and operations stand bare, without a circle or a plate:
  `DS::PlainIcon`.
- A row of operations on a phone says a name once: a category or a shop equal to the title is left out
  of the line under it (`repeats_title?`, `utils/row_title.js`). The row keeps its height even without
  that line, so nothing jumps when a category is picked.
- A choice with a colour of its own (category, tag) is one rounded shape in a tint of it, filled with
  the colour once chosen: `TintHelper`.
- An operation has the same window on a phone whether it is new or recorded: a field is changed in
  `phone_entries/_fields`, never in one of them.
- What else is entered with an amount and a day has that window on a phone as well, built of the parts
  in `phone_entries/`: the amount on top, large; the days as buttons; the accounts with their logos;
  the rare fields under «More». A vehicle is the example: `vehicles/_phone`.
- A list of accounts and of other things to choose from is one `DS::Select`, with a heading over each
  `group`.
- A switch between views of the same figures («Map / List», «Chart / Table») stands on the title row of
  its section, on the right, and is gone while the section is closed: `shared/_view_switch`, with
  `view_key` in the section. What belongs to one view only, such as the legend of a chart, is inside
  that view. Filters and switches between pages are not that and stay above what they change.
- The main action is a wide button at the bottom, above the keyboard.
- What else can be done with an operation stands under «Ещё» as wide outlined buttons of one size
  (`size: :lg, full_width: true`), a switch as a row as tall (`transactions/_switch`). No fold inside a
  fold, no text beside a small button; what needs explaining is explained in the question that follows.
- A button in the corner or at the end of a frame stands equally far from the edges it is near, also when
  its background shows only under a finger. In a row it is as tall as the row allows: `bills/_action_row`.
- An answer given in a window («Paid», «Skip», yes or no) leaves the window open: the outcome stands
  where the button was, with «Undo» beside it. A way back is never hidden in a menu, nor called by the
  name of a state («Reopen»): `bills/_payment_body`.
- A list has no filter for what is usual: everything is shown, and a switch only sorts it. What is
  paused or finished is folded below: `bills/_payments`.
- Something that is no operation yet and waits for the person (a BLIK payment without its amount) stands
  over the days in a tray of its own, in a dashed frame on the tray itself, its words paler than those of
  an operation: `transactions/_unfinished`. The whole row opens the form, what to do is said in it as a
  link, and «×» at its end deletes after a question.
