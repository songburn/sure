# Family budget on Sure: project plan

A private fork of [Sure](https://github.com/we-promise/sure) (AGPL-3.0) that replaces Money Lover
for one family: two users, one shared money pot, PLN as the main currency, a home-screen PWA on
iPhone. This file is the living plan: update it as decisions are made and features land.

Last updated: 2026-12-26.

## Ground rules

- **Small core diff.** New things go into their own models, controllers, views and locale files.
  Edits to upstream files stay small and are listed in [Core changes](#core-changes), so merges
  from upstream stay painless.
- **Reuse first.** Before each feature, check Sure and its open PRs; take what exists.
- **Fork-only files** live under `family/` (docs, deploy files) and in new files elsewhere.
- **Russian UI**, Sure's design language, mobile web fully usable.
- **One feature at a time.** Before starting one, go through its scope with the owner and get a
  yes: this plan may lag behind what the owner now wants. After it the owner reviews the result.
- **No push** without the owner's approval; design changes need a screenshot and an explicit OK.
- Commit messages and docs in English.

## Repository layout

| Remote | What | Push |
| --- | --- | --- |
| `upstream` | `github.com/we-promise/sure`, read-only source of updates | disabled locally (`DISABLED` push URL) |
| `origin` | `github.com/songburn/sure`, the owner's **public** GitHub fork | only with the owner's approval |

The fork is public (decided 2026-12-21). Nothing personal goes into it: no exports or bank files
(`family/.gitignore` blocks `private/`, CSV, XLSX), no `.env`, no real domain, paths or names.
Commits use the GitHub noreply address (repo-local `user.email`). Never press GitHub's
«Sync fork»: it would pull upstream's alpha `main`. In the Actions settings the upstream workflow
«Publish Docker image» stays disabled: it would build every push a second time.

- `main` is the fork. It starts at upstream's stable tag **v2026.12.9**
  (image `ghcr.io/we-promise/sure:2026.12.9`, the same digest as `:stable` on 2026-12-20).
- Feature work happens on branches off `main`, merged after review.
- **Upstream updates:** `git fetch upstream --tags`, then merge the next *stable* tag
  (date tags without a suffix, e.g. `v2026.12.20`) into `main`. Avoid merging upstream `main`
  directly: it is the alpha channel. Before each merge, do the
  [privacy check](#privacy-check-before-an-upstream-update) and the [library check](#library-check).
- Upstream uses two tag schemes; date tags (`v2026.M.D`) are the current releases, the
  `v0.7.x` tags are legacy compatibility aliases.

### Privacy check before an upstream update

Sure's authors collect usage events by default. The fork turns them off with
`POSTHOG_FEEDBACK_ENABLED: "false"` in [`compose.yml`](deploy/compose.yml) (2026-12-23), but a new
release can add another event, recipient or switch. Before merging, compare the release we run
with the new one (in bash):

```bash
old=v2026.12.9   # the stable tag we run
new=v2026.12.20  # the stable tag to merge
code="app config lib vendor/javascript"

# 1. Addresses that were not in the code before
hosts() { git grep -hoiE '(https?|wss?)://[a-z0-9.-]+' "$1" -- $code | tr A-Z a-z | sort -u; }
comm -13 <(hosts $old) <(hosts $new)

# 2. New lines about statistics, and new dependencies
git diff -U0 $old $new -- $code | grep -iE '^\+.*(posthog|telemetry|analytics|usage|sentry|tracking)'
git diff -U0 $old $new -- Gemfile package.json config/importmap.rb

# 3. New environment switches
envs() { git grep -hoE 'ENV(\.fetch\(|\[) ?"[A-Z0-9_]+"' "$1" -- app config lib | grep -oE '[A-Z0-9_]{3,}"' | sort -u; }
comm -13 <(envs $old) <(envs $new)

# 4. Our switch still exists and still guards every event
git grep -n 'POSTHOG_FEEDBACK_ENABLED' $new -- config/initializers
git show $new:app/models/usage.rb
```

- Read every hit, and the release notes. The search is by words and literal addresses, so it can miss
  an address assembled in code or a new library that sends data by itself: look up each new gem.
- Anything new that sends data out is turned off in `compose.yml` in the same merge. If it has no
  switch, or is needed for a feature, tell the owner what goes where and wait for a decision.
- After the NAS updates, the site's `Content-Security-Policy` header must not list PostHog.
- Tried on v2026.11.30 → v2026.12.9: step 2 finds the new daily API event; step 1 finds nothing,
  because it went to the same address. So neither step replaces the other.

The whole code was looked through on 2026-12-26 at v2026.12.9 plus the fork's own changes: no hidden
sign-in, sender or disguised code found by searches, Brakeman and reading the sign-in and API code.
`mobile/` and `desktop/` were left out. From here only the difference between two releases needs
reading. The difference from Maybe is no shortcut: about nine lines in ten were written after it.

### Library check

Before each upstream merge, and once a month without one. Fixes for libraries reach upstream's
alpha `main` weeks before a stable tag, and the fork's image is built without checking them.

```bash
# 1. Known vulnerabilities of the gems and of the JavaScript libraries
bundle exec bundle-audit check --update
bin/importmap audit

# 2. How upstream fixed them, and what a new release changes (old, new as above)
git fetch upstream main && git log --oneline $old..upstream/main -- Gemfile Gemfile.lock
git diff $old $new -- Gemfile Gemfile.lock .bundler-audit.yml vendor/javascript

# 3. The YAML library in use: 5.5.4 or newer
bundle exec ruby -e 'require "psych"; puts Psych::VERSION'
```

- Take the versions upstream already runs, so that the next merge finds the same lines. Then run
  all tests.
- `bundle-audit` reads `Gemfile.lock` only. A library that ships with Ruby and is not in that file
  goes unseen: upstream lost its `psych` fix this way, so our `Gemfile` names `psych` itself. When
  a gem disappears from `Gemfile.lock`, check which version is used instead.
- `.bundler-audit.yml` hides findings on purpose. Read it: now it holds one, CVE-2026-159134
  (a crafted PDF keeps `pdf-reader` busy, no fix released). Import only PDF files from your own bank
  until it is fixed.
- A changed file in `vendor/javascript` must be the same as the published build it names.
- Done 2026-12-26: 12 gems with known vulnerabilities updated ahead of upstream's next stable tag.

## Local tests on the owner's Mac

Set up 2026-12-22: Homebrew `ruby@3.4`, `postgresql@18` and `redis`, gems in `vendor/bundle`.
Neither database runs as a service; both are started for a test run and stopped after it, with
the test cluster in `tmp/testdb` (git-ignored).

- The `openssl` gem 4.0.1 does not build against OpenSSL 4: `bundle config set --local
  build.openssl --with-openssl-dir=/opt/homebrew/opt/openssl@3`.
- Rails does not boot without libvips. It is not installed; test runs point `LD_LIBRARY_PATH` at
  a folder holding a prebuilt copy named `libvips.42.dylib` (sharp's npm package contains one).

## Deployment

- Synology DS220+ (6 GB RAM), Docker via Container Manager, one compose folder.
- The owner's own domain through the existing Cloudflare Tunnel; Cloudflare Access in front
  (both users by email; a service token for the Shortcut). Domain and paths live only in `.env`
  on the NAS, never in this public repo.
- Phase 1 (step 2): the stock upstream image, compose in [`family/deploy`](deploy/README.md).
  Running since 2026-12-21. First boot on the NAS took a few minutes with an empty web log
  before `/up` answered.
- Onboarding «Closed» also blocks sign-up by invitation (`RegistrationsController#ensure_signup_open`),
  so it is closed only after every family member has joined.
- Phase 2 (running on the NAS since 2026-12-22, first version `2026.12.9.1`): our own image, built by
  `.github/workflows/family-image.yml` on a push to `main` after the tests, to
  `ghcr.io/songburn/sure` (public, so the NAS pulls without a login). The NAS updates itself with
  [`family/deploy/update.sh`](deploy/README.md#updating) every 15 minutes, modelled on Shorts
  Editor (owner's choice). Added for Sure: a backup before each update, because a new version may
  migrate the database.
- Memory budget: web ≈ 350 MB, worker ≈ 300 MB, Postgres ≤ 512 MB, Redis ≤ 128 MB, all with
  `mem_limit`; no AI threads.
- Backups: `sure-backup` daily on the NAS (consistent dump, short-term undo) plus an
  rclone-encrypted copy in Cloudflare R2 (chosen by the owner, 2026-12-20).

## What Sure already has

Researched on upstream `main` (72b37660e, 2026-12-20); the headline items (FIFO lots, Frankfurter
v2, category-rule CTA, Bills/recurring, account shares, env vars used by the deploy) were
re-checked on the stable tag v2026.12.9 that the fork is based on. Details may differ slightly
between the two; anything found missing at the tag arrives with the next stable tag.
Known difference: `RAILS_AI_MAX_THREADS=0` works only after 2026.12.9.

| Topic | Status in Sure | Gap for us |
| --- | --- | --- |
| i18n | Rails I18n everywhere; `ru` ≈ 80 % of `en` keys, English fallback; user locale in Settings → Preferences | Missing keys (dashboard, rules CTA, imports, settings); English month names in d3 charts. Upstream PR #4436 «Complete Russian localization» is open |
| Mobile / PWA | Manifest (`standalone`), apple-touch-icon, service worker (offline page + push), bottom tab bar, add/edit/delete in a responsive drawer, inline category change | Bulk selection is hidden below `lg`; not yet seen on a real phone |
| Family / users | `User belongs_to :family`, roles guest/member/admin/super_admin, invitations; account owner + `AccountShare` (full_control / read_write / read_only) | No "who" on a transaction. The second user needs `full_control` on the «Семья» account to add/delete |
| API & keys | `/api/v1`, `X-Api-Key` (read / read_write) from Settings → API Keys; `POST /api/v1/transactions` with `external_id` idempotency; no rate limit when self-hosted | No card field, no exact PLN amount, category/merchant only by UUID |
| Rules | Conditions on name, amount, merchant, category, tags, notes, account; operators contains/starts/ends/regex; actions: category, tags, merchant, name, notes, exclude, Bayes and LLM categorize. Per-rule «apply immediately» runs on every create/update (UI and API) | `apply_immediately` defaults to off. Merchant condition is by id (use name rules) |
| Learning from edits | Built in: after a manual category change a CTA offers «Create rule» (prefilled with the full name) | Untranslated; condition uses the full name instead of a shorter substring |
| Multi-currency | Entry currency may differ from the account; rate at entry date; per-transaction `exchange_rate` override honoured by balances | No NBP provider (but Frankfurter v2 can serve NBP, see feature 2). Reports seem to ignore the override (one file read, to verify) |
| Recurring / subscriptions | Large «Bills» subsystem: detection from history, manual items, `bill_type` subscription, frequency, next date, `notify_days_before`, matching to transactions, ICS feed | Behind the per-user *preview* flag. Manual and API entries are matched after the account's sync (about 30 s). Never writes a transaction itself; no push before a payment: both added in feature 5 |
| Web push | Implemented (VAPID keys in the environment, service worker handler), used for insights | Bills wired in feature 5; insights removed, see [Notifications](#notifications) |
| Transfers | Kinds incl. `investment_contribution`; Reports section «investment flows» | Contributions count as spending by default: turn off `investment_contributions_as_spending` in Preferences |
| Investments | Account subtypes `brokerage`, crypto `exchange` (`ike`, `ikze` only on upstream `main`); trades with fee; holding lots; **FIFO or average cost per account**; realized gains from lot disposals; portfolio-level FX effect; net worth series | Realized gains converted at sale-date rate (not the Polish NBP method); no per-position price-vs-FX split; Yahoo has no `.WA`/XWAR mapping (to test); market data Mon–Fri only, so crypto has no weekend prices |
| Price providers | Twelve Data, Yahoo, Tiingo, EODHD, Alpha Vantage, Binance public (crypto), MOEX, … ; FX: Twelve Data, Yahoo, MOEX, Frankfurter | No Stooq / CoinGecko; add only if Yahoo/Binance fall short |
| Reports | Reports page: net worth, monthly trends with savings rate, spending vs normal, investment performance and flows, category breakdown, biggest expenses; periods incl. custom; CSV export. Dashboard: sankey, donut, net worth | Month vs average, trips, subscriptions totals |
| Imports | CSV import with column mapping, category/tag/account mapping, `RuleImport` | No Money Lover format; no merchant column; no rule generation |
| Loans | `Loan` accounts, `loan_payment` transfers | Nothing blocks debts later |
| Budgets / goals | Present, one nav slot (`plan_nav_item`) | Hide (nav + reports section + budget insights) |
| Backups | `bin/sure-backup` service (daily, keeps N days, includes DB, files, `.env`, compose) and an rclone off-site service | Choose the off-site target |

## Features, in order

Order agreed with the owner: 1 → 2 → 3 → 4 → 9 → 5 → 7 → 6 → 8.
Each entry: what to reuse, what to build, open points.

### 1. One family pot

- Reuse: one manual account «Семья» (PLN) owned by the owner, shared with the second user as
  `full_control`; family `default_account_sharing: shared`.
- Dropped (owner, 2026-12-21): **paid with** (card / cash). The owner does not use it; the
  Money Lover export has a single wallet.
- Deferred (owner, 2026-12-20): **who** entered a transaction. Not important now; revisit later
  (a cheap stand-in is a tag per person).
- Dropped: bulk selection on mobile (owner never uses it).
- Russian (2026-12-22): the 1,700 strings missing at our tag are in `config/locales/family/ru.yml`,
  taken from the still open PR #4436 without its code changes. Upstream files load later and win,
  so the file can go once a stable tag contains the PR. Left for that PR: country and language
  names, «декабря 2026» instead of «декабрь 2026», some hard-coded English.
- Budgets and goals are hidden: no menu entry, no report card while no budget is set up. The
  pages still open by address, and Preferences still has their settings.
- Home-screen app (iPhone, owner's first look 2026-12-21), core layout fixes:
  - the top edge is blurred: iOS 26.1+ blurs the top of a home-screen app that asks for the
    `black-translucent` status bar, and nothing on the page can stop it (WebKit bug 317153: remove
    the key). A sticky solid top bar, tried first, did not help on the owner's iPhone; it stays,
    since iOS takes the status bar's colour from it. The tag is gone from `_head.html.erb`. iOS
    reads it when the icon is added, so each phone needs the icon deleted and added again, before
    notifications are turned on there;
  - the bottom drawer stops short of the screen edge: `DS::Dialog` pads the `<dialog>` itself
    with `env(safe-area-inset-bottom)`; move that padding inside the drawer panel so the panel
    reaches the edge and only its content clears the home indicator.
  Both are small core edits; list them under Core changes and offer them upstream.
- Settings screens have many untranslated strings; the main screens are mostly translated.
- Keep debts possible later (do not change account/transfer semantics).

### 2. Multi-currency

- Nothing to build (owner, 2026-12-22): Sure's own source is close enough. Entry currency and the
  rate of the transaction day already work, through Frankfurter's blend of central banks.
  Compared with NBP on the 64 NBP days from 2026-09-22 to 2026-12-21: EUR differs by 0.09 % on
  average (0.34 % at most), USD 0.14 % (0.46 %), GBP 0.12 % (0.27 %), CZK 0.07 % (0.29 %).
- Dropped: pinning the source to NBP (`providers=NBP` in Frankfurter v2 would do it).
- Not doing (owner, 2026-12-20): an «exact PLN amount as charged by the bank» input. Foreign
  amounts are entered as is and converted at the rate of the day. Sure's existing
  per-transaction rate stays available in the web form but is not part of our flows.

### 3. Auto-categories via rules

- Reuse: rules, `apply_immediately`, the category-rule CTA.
- Build: default `apply_immediately` on for new rules; CTA proposes a shortened substring
  (merchant-like part of the name) and lets the user edit it; translations.
- Done 2026-12-22 (branch `feature/instant-rules`): rules from the form, the categorize wizard and
  `RuleImport` start with «apply immediately» on. An existing rule keeps its setting on a new
  import, so load the owner's file only after the NAS runs this version.
- Rules from history (list approved by the owner): one rule per category, «name contains any of»
  short merchant words, 11 rules in `family/private/sure-rules.csv` (source
  `category_rules.json`). They start on 2026-12-22, so the history stays as it is. A category
  set by hand is locked and rules leave it alone.
- Rules write themselves (2026-12-26, the owner's wish: no more «create a rule?» prompt). A category
  picked by hand for an operation of the last 30 days becomes the rule of its shop
  (`Rule::ShopCategory`): «name starts with the shop's short name (`Rule::ShortName`), income or
  expense → category», from the day of that operation on. A wrong category now and then is fine
  with the owner, none at all is worse.
  - The shop's rule is rewritten in silence. A rule for many shops stays as it is; the shop's own
    goes above it.
  - A question comes only when operations the rules have filled would change: «Только эту» (the
    rule stays and never asks about this shop again, `rules.category_settled`), «Все новые»,
    «И прошлые». Categories picked by hand are locked and never count. The page behind it is dimmed
    (the owner's request).
  - Nothing is learned from transfers and their fees, parts of a split, bills and operations
    without a name. Before this a rule by name could reach a transfer and its fee.
  - Off switch: Настройки → «Запоминать категории магазинов» (upstream's `rule_prompts_disabled`).
    On by default; a migration switched it on once for those who had silenced the old prompt.

### 4. Apple Shortcuts endpoint

- Reuse: `POST /api/v1/transactions`, API keys, `external_id`.
- Build (branch `feature/quick-entries`, started 2026-12-22, ahead of features 1–3 because the
  45-action shortcut annoyed the owner): `POST /api/v1/quick_entries` with two fields, `text`
  (line 1 the amount as Wallet shows it, then the merchant) and optional `notes`. The server
  decides the rest: amount and currency from the text, today in the family's time zone, the key
  owner's default account (the star in the account menu; «Семья» must be starred), category
  from «apply immediately» rules.
  - Unreadable or zero amounts and unknown currency symbols are refused with 422, never guessed.
  - Success and failure both return a `message` in the user's language, so the shortcut shows
    one notification without conditions.
  - Since 2026-12-22 also `amount` and `merchant` as separate fields (the owner's choice), `text`
    still works. The first real payment failed: the shortcut sent the whole transaction, and iOS
    turns that into the merchant's name alone. The fields must be «Транзакция › Сумма» and
    «Транзакция › Продавец». A payment without an amount is refused with its own message.
  - The merchant name is not locked (the stock API locks it), so a rule can rename it.
  - The first real Apple Pay payment came through on 2026-12-23. Since then the merchant field is
    filled in too (the owner's request), with an existing merchant of that name or a new one.
  - During a trip the operation joins it (feature 7).
- Cloudflare Access: service token headers `CF-Access-Client-Id` / `CF-Access-Client-Secret`.
- Deliverable: step-by-step Shortcut build guide.
- First pass (2026-12-21): a Shortcut on the stock API, before any fork code: categories fetched
  from `GET /api/v1/categories?per_page=100` (max 100 per page), account id fixed, amount sent
  with `nature: expense`, rules marked «apply immediately» run on it (`apply_immediate_rules_later`).
  The fork endpoint is built only for what this pass shows missing (category by name, defaults).
- What the owner actually uses (2026-12-22): no questions at all. A Wallet «Транзакция»
  automation fires on each Apple Pay payment and passes amount and merchant; category comes from
  rules. The shortcut is generated from a script and signed with `shortcuts sign`; the
  automation is made by hand on the iPhone. Pitfalls found: the API reads `amount` with `to_f`
  (send a dot, a comma drops the cents); Shortcuts' Calculate reads "12.50" as 12 in a Russian
  locale; foreign payments go in their own currency (€/$/£ from the Wallet text). Live test
  passed 2026-12-22, and the owner has built the automation on the iPhone. The owner finds 45 actions too heavy: the feature 4 endpoint should take the
  raw Wallet text and default date and account, so the shortcut is one request.
- Short shortcut «Sure Pay» (2026-12-22): 6 actions, of which 3 hold the keys, one request, one
  notification with the server's `message` and no title (iOS already shows the shortcut's name).
  On the owner's iPhone the keys and the request work (2026-12-22), and the Wallet automation
  calls it; the first real payment through it is still to be confirmed.

### 9. History from Money Lover

Export facts (owner's file, 2026-12-21): UTF-16 LE, tab-separated, CRLF; columns
`Id, Дата, Категория, Сумма, Валюта, Примечание, Кошелёк`; dates `DD/MM/YYYY`; signed amounts
with a dot (expenses negative); one wallet, PLN only; 77 flat categories (no parent groups in
the export); most notes empty, Apple Pay notes look like `Apple Pay - <merchant>[ - <amount> zł]`.
Stock Sure's CSV import cannot read it as is (comma or semicolon only, UTF-8), so a trial
import goes through a converted file kept in `family/private/`.

Trial import (2026-12-22): the converted file's total matched Money Lover, but Sure showed a
balance about 14k too high. Cause: the account was created before the import with the default
opening date (today − 2 years), and stock CSV import does not move the opening anchor, so
everything before that date was cut off. `Account#ensure_opening_anchor_precedes_entries`
exists but CSV import does not call it. Fixed on the trial account by moving its opening date;
the owner confirmed the balance on 2026-12-22. The preset must create the account with its opening
date before the first entry (or call that method after import); worth an upstream PR.

**No final import (owner's decision, 2026-12-22, replacing the one of the same morning).** The
history already loaded into Sure stays, and it is corrected in place: nothing is deleted and
loaded again. Money Lover is only a source to check against. To do in Sure:

1. Done by the owner by hand (2026-12-22): the two wrong amounts, kept for reference in
   `family/private/import_corrections.json`. Money Lover may still hold the old ones, so step 4
   must not take them for missing payments.
2. Restore the past trips, **before** step 3: the old travel categories are the only sign of what
   belonged to a trip. Ten trips with draft names; the owner renames them in the app and adds
   tickets and lodging paid in advance.
3. Move operations from the old categories to the agreed ones and remove the emptied ones, with the
   exceptions in the complaints below. Investments are left for feature 6.
4. Done by the owner (2026-12-23): a fresh Money Lover export compared with Sure, the missing
   payments added. Money Lover is no longer needed.

Steps 2 and 3 were one command, run by the owner on the NAS on 2026-12-22 with the plan in
`family/private/history.json`. The owner looked through the trips and categories on 2026-12-23, and
the command was removed; its code is in `30d9fec8b`.

Not needed any more: a Money Lover preset for the CSV import.

### 5. Subscriptions (MVP)

Agreed with the owner on 2026-12-22: Sure's own Bills section is the subscriptions screen, no
separate one is built. Built the same day:

- Reused as is: detection from history, a payment's drawer, history of price changes. Each user turns the preview features on in
  Preferences; that also brings, on desktop, Portfolio. Insights came with it too and are gone,
  see [Notifications](#notifications).
- **Record automatically**, a switch on a bill: on the due date the payment is written into the
  ledger with the bill's name, amount and category, and the bill is marked paid. Subscriptions are
  charged to a card on file, so Apple Pay never reports them. A missed day is caught up; the time
  before the switch and pauses are not filled in; a payment entered by hand under the same name is
  not written twice; a deleted one does not come back. To change a price, edit the bill: detection
  no longer touches the amount or the day of such a bill.
- **Remind 7 days before**, a switch meant for rare payments: one push per due date to every phone
  with notifications on. It names the bill, the amount and the date. Needs the VAPID keys on the
  NAS (`family/deploy/README.md`, «Phone notifications»).
- Both run in `RecurringAutomationJob`, daily at 7:30 UTC, and are stored in existing columns
  (`matcher_hints`, `notify_days_before`): no schema change.
- A new bill can be created as a subscription right away (upstream: only after saving).
- Automatic recording is on by default for subscriptions (owner, 2026-12-22): for a new one, for a
  bill turned into a subscription and for a confirmed suggestion. Once switched off it stays off.
  Rent and other bills start without it. A migration switched it on for the active subscriptions
  that have an account; it writes nothing from the past.
- The operation window has one button for all this, «Регулярный платёж → Создать». Upstream
  shows «Отметить как регулярную» beside it, which made the same bill in one tap without asking for the
  type, schedule or recording. That button stays only for users without preview features.

**The page «Платежи»** was rebuilt on 2026-12-24 and again on 2026-12-31, each time from a mock-up
the owner approved, phone first:

- One list of every regular payment (`Bills::RegularList`), transfers between own accounts too. The
  switch only sorts it: by date, where it starts, the overdue ones first and then the nearest; or by
  cost, the dearest first. A payment that is paid stands by its next date. Paused and finished ones
  are folded below. Until 2026-12-31 there was a page per month beside the list of all.
- What matters about a payment is said in its own row: overdue, an operation to check, a trial
  about to end, a recent rise in price. All the row does is open the window.
- The window (`Bills::PaymentWindow`) says the amount, the date, whether the payment records itself
  and what was paid before; a payment there opens its operation. The curve is drawn only when the
  amounts differed.
- What a person can say about a payment is «Оплачено», «Пропустить» (in «⋯») and yes or no to an
  operation that looks like it (`Bills::PaymentsController`, `RecurringTransaction::ManualPayment`).
  The window stays open and says the outcome with «Отменить» beside it, until the next one is due.
  There are no «Управлять оплатами» and «Открыть снова» any more: a payment reopened by accident could
  not be closed again in a way one would find.
- Rare, so out of the way: «Выбрать операцию» in «⋯» takes an operation the app did not recognise as
  the payment (`Bills::OperationSearch`), and «Отвязать» in the window of an operation parts it from
  the payment it was linked to by mistake (`bills/_operation_payments`). The operation stays, the
  payment waits again and the matcher does not link the two anew. An operation written for the
  payment has no «Отвязать»: it is deleted instead.
- «Оплачено» writes the operation, dated today, as the automatic recording does (`PaymentRecorder`);
  «Отменить» deletes it again, but never an operation that was only linked. A payment that records
  itself has no such button until it is late.
- «⋯» holds the income plan, a new income, detection, the calendar feed and the review with AI.
- Old links still work: `view=calendar&month=`, `view=subscriptions` and `view=all` open the list.
- Upstream's `bills/{index,all,calendar,drawer,history}` with their partials and the window
  `recurring_occurrences/show` stay in place unused, so that merges don't conflict. What upstream changes there does not reach our page by itself.

### 7. Trip mode

Built 2026-12-22. See also «Trips and categories» in the owner's complaints below: no travel
copies of categories.

- `Trip` (table `trips`) is a tag with dates: start, end, who travels (nobody = everyone) and an
  optional currency. The tag carries the name and marks the operations, so the tag filters of
  Transactions and Reports work for trips. Deleting the tag deletes the trip and the other way
  round; the operations stay. An existing tag becomes a trip when a trip takes its name.
- `Trip.mark` tags new spending dated within the trip, from the web form and from Apple Pay
  (`QuickEntry`). Income, transfers, imports and automatically recorded bills are not tagged. For
  a trip of one member only what that member records counts, and it wins over a family trip. The
  tag is not locked and is never put back once removed.
- During a trip the web form starts in its currency. Apple Pay keeps reading the currency from the
  text; the trip only settles a shared symbol such as «kr».
- «Собрать по датам» (`Trip::Collection`) lists all spending of the trip's dates with ticks; at
  first everything is ticked except payments of confirmed regular bills. A trip that has already
  begun opens this page right after it is created. What the trip holds outside its dates stays.
- Tickets and lodging paid in advance: add the trip's tag on the operation. The bulk editor works
  too, but it replaces all tags of the chosen operations, as upstream does.
- `Trip::Summary` counts like Reports: the total in the family's currency less refunds, what was
  paid outside the dates, the average per day of the trip, categories, and foreign sums as paid.
- Opened from Reports. Parts of a split operation start with its tags, so a trip is not lost.
- Not built: a trip budget, a map, separate travel categories.
- Past trips are restored in place, see feature 9.
- Everywhere tags are listed, trips come first, the latest on top (owner, 2026-12-23): the scope
  `Tag.alphabetically`. The trips page is sorted by date too.

### 6. Investments

Scope from the owner (2026-12-23): BTC on an exchange plus shares and funds, US and European, no
Polish ones. Purchases are entered by hand. Everything needed for that is in Sure:

- Accounts: «Криптобиржа» for BTC (a «Криптокошелёк» takes no manual trades) and a brokerage for
  shares. An IKE account can be a plain brokerage one: our tag has no IKE type (upstream `main` has).
- Trades with fees, FIFO or average cost per account, the result in PLN with the exchange rate in it.
- Prices: Binance (BTC, daily since August 2017) and Yahoo (US, Xetra, Amsterdam, London), checked
  2026-12-23. They update from Monday to Friday, which is enough.
- An investment is a transfer: first «Семья» → the investment account, then the purchase. A purchase
  without the money drives the account's cash below zero. For purchases made before Sure the money
  comes from the opening balance, dated before the first one. The old «Инвестиции» operations
  become transfers by hand, from the category menu.
- To keep transfers out of spending: Preferences → «Считать переводы в инвестиции расходами» off.

Built 2026-12-23: on phones the Portfolio has a line per position instead of the table, whose value
and result were cut off. Since 2026-12-24 it is in the bottom bar, in the place Home had.

BTC as a position (built 2026-12-23, owner's request). An account kept in BTC counts in net worth but
has a flat chart, no position and no purchase price, and rounds its amounts to four places. So:

- A new crypto account opens with BTC: how much, since when and, if known, the price, in total or for
  one BTC, in PLN, EUR or USD. The account is always in the family's currency, holds the BTC as a
  position (`BTCUSD`, Binance), and its opening balance is the cost, dated the day before.
- Without a price the units count as moved in: the account shows the value and no gain until the cost
  is set in the position's lots.
- A transfer to such an account takes «Куплено BTC» and books the purchase for the money that arrived.
  The trade keeps the transfer's id in `extra`: it follows a corrected amount and is deleted with it.
- The owner's old account, kept in BTC, was converted with a one-off button, removed the same day
  (its code is in `e1eb577fa`).
- The Portfolio opens with value, invested, gain and a chart, and has a currency menu (PLN, EUR, USD)
  remembered per user; the charts of investment accounts follow it. Reports stay in PLN.
  What was invested converts at the rate of each purchase (`InvestmentStatement::InCurrency`), today's
  value at today's. So for an account kept in EUR the gain in PLN differs from one converted
  whole at today's rate. The «gains» chart of an account stays in its currency.
- Rates for a picked currency come with a job at once and then with the daily import.

The period of the charts (built 2026-12-24, owner's request: chosen as in Reports, on every page).
The Portfolio and the account page have the kinds of Reports (`PeriodSelection`, the concern
`PeriodSelectable`, views in `period_selections/`): a menu, arrows, a grid of months, own dates. The
kind picked last is remembered for both pages, and they open on its current period; own dates are not
remembered. Loan accounts keep upstream's list, whose chart reaches into the future. «Операции» has a
picker of its own, agreed with the owner before.

«Всё время» of the Portfolio starts at the first investment, the first day its accounts were worth
anything, less a twentieth of the time since then (owner's request, 2026-12-26). So the line is seen
to rise from zero, and the zero opening balance of an account opened empty does not stretch it.

Not doing (owner): an IKE type, an import of trades with fees, weekend prices, a split of the
result into price and exchange rate, tax-grade gains (taxes are done in another app).

### 8. Reports

- Reuse: Reports page sections. «Spending vs normal» already compares a month with the average
  of the year before by category; the net worth chart already counts investment accounts.
- The page to read (owner, 2026-12-23: the top is overloaded):
  - header: the kind of period is a drop-down menu beside the link to trips; no subtitle, no tag
    filter (tags are trips here) unless a link applied one; «Today» only on a past period; when
    the report was built stands at the bottom; no print button on phones;
  - income, expenses and savings in one row, whole amounts, the change beside the heading;
  - the change compares calendar periods, an unfinished one with the same days of the one before;
  - savings are what is in the cash accounts at the end of the period, or now, and the percentage is
    how that changed since the period began (owner, 2026-12-26: income less expenses was confusing
    there). It stays in the months table. No savings under a trip filter (`Reports::Savings`);
  - sections: by category, trends, net worth, investments. A member who has dragged sections
    keeps their own order. A single month has no trends section;
  - on phones the breakdown and the months are lists that fit the width; subcategories open on tap;
  - Russian months in the nominative («декабрь 2026»), chart dates in the family's format.
- The second round (owner, 2026-12-23):
  - «Spending vs normal» and the breakdown are one section, «По категориям», with a switch
    between a map and a list; the choice stays on the device. The map holds main categories
    only, in their own colours, those under 2.5% in one tile. The normal total stands above it,
    and the list marks a category that is 15% or more away from normal;
  - no «Biggest expenses» on the page (the printed report still has them);
  - net worth only from half a year on, in one row, debts only when there are any;
  - investments in one row with contributions and withdrawals, then the positions; tax
    treatment and accounts under «Подробнее»;
  - below the sections: subscriptions a month and a year, trips and their share of the spending;
  - no «Preview» badge or dot anywhere in the app.
- No home page (owner, 2026-12-24). The app opens on «Операции», and what Home showed is in Reports,
  where the one period on top controls everything:
  - «Расходы по дням», in the report for a month only: spending as it adds up, against the average
    of the six months before (the owner chose it over the month before). Months from before the first
    operation don't count. The usual sum is said here only, so «По категориям» leaves it out;
  - «Доходы и расходы» in place of the trends: the same months as bars or as a table. A month is
    shown at the end of its half year, a period over two years by year. Upstream's category trend
    under the table is not shown (owner, 2026-12-26): its code stays unused;
  - a category's months (owner, 2026-12-26): in a report of three months or more an open category of
    the list shows its spending as a column a month, split into subcategories by shades of its
    colour, whose list below is the legend. A tap on a column gives that month's amounts and links,
    and only dims the others: no frame. A period over two years goes by year. The average is of
    finished months. Built from the list's own figures (`Reports::CategoryMonths`), drawn as plain
    boxes. On a computer it stands in for the subcategory rows while it is open;
  - «Денежный поток» for any period. Neither it nor the daily line shows under a trip filter. What
    was spent above the income comes from «Сбережения», in blue, not from a «Дефицит» (owner, 2026-12-26):
    it was earned in an earlier month;
  - «normal» is the average of six months for a period of up to half a year, of a year for a longer
    one. The API keeps a year;
  - net worth stays as it was in Reports; balances by account were not moved;
  - a section missing from a saved order goes after the one it follows by default.
- Refunds: money that came to a category of spending lowers the spending of that category in every
  figure of Reports, the printed report and the CSV (`Reports::Refunds`, `Category::Sides` tells
  the categories apart). `IncomeStatement`, budgets and the assistant count as upstream does.
- «Не учитывать в статистике» (owner, 2026-12-24) is for a big operation that spoils the picture of
  usual spending. It works as investments do: apart, but not lost.
  - Not counted: income, expenses, categories, the daily line, «normal», and the sums of a day and of
    what the filters found in «Операции»;
  - counted: the net of a month, a branch of its own in «Денежный поток», the cost of a trip, balances. The page
    of a merchant counts it too;
  - a line under the summary, «Вне статистики», opens the list of such operations (a filter of
    «Операции»). Nothing under the months table says what its net counts (owner, 2026-12-27);
  - the flag is upstream's `entries.excluded`, which the app also sets on rows another one replaces
    (`Transaction.outside_statistics` tells them apart). Operations of investment and crypto accounts
    are left out of the line for that reason;
  - the CSV export, budgets and the assistant's income statement leave these operations out.
- Vehicles bought and sold (owner, 2026-12-26) have a line of their own under the summary and a branch in
  «Денежный поток», like investments: no spending, but counted in the net of a month
  (`Reports::VehicleTrades`). Fuel, insurance and repairs stay ordinary expenses. See feature 10.
- Investments have such a line too (owner, 2026-12-26), `Reports::InvestmentTransfers`: what went in
  less what came back to the accounts one pays from, as one figure; vehicles have one figure as well.
  The net of a month counts it, as it does vehicles. No line when contributions count as spending.
- «По категориям» and «Доходы и расходы» (owner, 2026-12-26 and 27): the switch between views is on the
  title row, see [DESIGN.md](DESIGN.md#look). In «По категориям» the usual spending is no amount but a percentage beside «Расходы»,
  bare, with no icon; a tap on it says it in one line of words (owner, 2026-12-27).
- To do apart (owner): the header, together with the left panel, which he would rather not have. The
  accounts and «Новый счёт» live there until then.

### 10. Vehicles

- The owner (2026-12-26): a car appeared out of nowhere, as an opening balance, and never lost value.
- The form of a vehicle asks what it cost, when, and which account paid. The app books a transfer: the
  account loses the money, the vehicle gains it, the net worth stays. The vehicle is worth nothing
  until that day (`Vehicle::Purchase`, linked by `vehicles.purchase_transfer_id`).
- A purchase already recorded as an expense, or as a transfer into the vehicle, can be picked instead of
  an account; its own day and amount then count (`Vehicle::PurchaseSources`).
- Transfers change what a vehicle is worth; upstream took the money and left the value alone. Other
  operations booked on a vehicle still leave it alone. A sale above the value takes it to nothing, a sale
  below leaves the rest, to be set to 0 by hand.
- Depreciation is a percentage a year of what the vehicle is still worth, taken off monthly from the day
  of the purchase or of the last value set by hand (`Vehicle::Depreciation`). It is worked out with the
  balances, without operations, so it is never spending. Every sync brings it up to date.
- Deleting or unlinking the transfer leaves the vehicle at its price.
- On a phone a vehicle has the window of an operation, one for a new and a recorded vehicle
  (`vehicles/_phone`, built of the parts in `phone_entries/`). A computer keeps the usual form.
- The migration takes a single transfer of exactly the vehicle's opening balance for its purchase. A
  vehicle with other transfers goes up or down by them at the next sync.

### 11. Payments from bank notifications

Agreed with the owner on 2026-12-31, after a few days of collecting real notifications from both
phones (Revolut in Russian, Millennium in Polish and English). They stay out of this repository.

- iOS 27 can run a shortcut when an app sends a notification. The shortcut passes it on as it came,
  one request to `POST /api/v1/bank_notifications` (`app`, `title`, `body`, `date`); the server
  reads it (`BankNotification`). `message` is null when there is nothing to show.
- Only the wordings of card payments that were really seen are read. Adverts and reminders have
  sums in them too, so everything else is ignored, never guessed at. Not seen yet, so not recorded:
  income, refunds, transfers, declined payments, Revolut in another language.
- Revolut names the shop, Millennium does not: such a payment is «Без названия» with the bank and
  the time in its notes.
- BLIK sends neither amount nor shop, and says nothing once paid (the owner keeps the notifications
  of transfers off). Such a payment waits over the list of operations, dashed: a tap opens the form of
  a new operation with its day, «×» takes it away. It is a `PhoneMessage`, not an entry, so it is in no
  sum or report, and only the person whose phone sent it sees it.
- Whatever a phone sends, from Wallet too, is kept word for word with what became of it
  (`PhoneMessage`, encrypted): Settings → «Сообщения с телефона», with a button to copy one that was
  read wrongly. Everybody sees their own. Nothing is deleted from there yet.
- One payment is one operation, whoever tells of it. Each operation remembers its reports in
  `transactions.extra["quick_entry"]` (`QuickEntry::Reports`):
  - Wallet («Sure Pay») and the bank: same person, amount and currency within 10 minutes. Wallet is
    normally first; if it is late, it fills in the shop. Two equal payments in a row stay two.
    One payment gets one message, Wallet's: the answer to the bank waits up to 10 seconds for Wallet
    and is then empty. «Sure Pay» cannot be the silent one, it shows a notification whatever comes
    (2027-01-02, the bank came first and both spoke);
  - a regular payment (`QuickEntry::BillPayment`): the same name within 3 days and 25 % of the
    amount, or the very same amount within a day (Apple charges for iCloud). The operation written
    in the morning gets the real amount; a charge that comes before the morning pays the bill;
  - typed by the same person on the same day with the same amount;
  - the same notification sent again, by its time to the second.
- The automation on the phone («Sure Bank», made by hand on each phone, with that person's own
  key): trigger «Уведомление» from the banking apps, run at once and also when locked; one
  request with the headers of «Sure Pay» and a JSON body of `app` (Приложение), `title`
  (Название), `body` (Текст) and `date` (Дата as ISO 8601 with the time); then, only if `message`
  has a value, a notification with it.
- The API key says whose payment it is, so each person needs a key of their own, in «Sure Pay» as
  well: with one key for two, their equal payments pass for one and their BLIK payments are mixed up.
  Anybody signed in can make one at `/settings/api_keys`; the menu shows that page to admins alone.
  The Cloudflare token only opens the door and may be shared.
- Local run of the whole suite: with `CI=true`. Without it the routes load lazily, and a worker
  that first needs them inside a test posing as production lacks the `/api/v1/test` ones.

### Notifications

The owner got too many (2026-12-23): insights pushed the same text for everything and again each
time their numbers moved, with no switch of their own. He needs neither the pushes nor the insights.

- The only push left is the reminder before a payment (feature 5), and only for bills with
  «Remind me» on. The message after an Apple Pay payment comes from the phone's own shortcut.
- Insights are off everywhere: not generated at night, no button at the top, no dashboard section,
  no «Предупреждения о бюджете» in Preferences, no tool or prompt for the assistant. `/insights`,
  which old notifications open, leads to «Операции».
- Upstream's insight code, tables and API stay in place unused, so that merges don't conflict; rows
  written before stay in the database. If a merge brings a new place that shows or generates
  insights, take it out too.

### Later (not MVP)

- Debts and loans.
- «Who» on a transaction.
- Far back burner: PIT-38 helper / tax-grade FX for realized gains (taxes are done elsewhere).

### Bank connections switched off

The owner connects no banks (2026-12-27) and wants that code out of the way: 27 connections to banks,
brokers and exchanges, about 102 thousand lines, a third of the app. Deleting it would make every
upstream merge a conflict, so one switch closes it: `BANK_CONNECTIONS_ENABLED`, `false` in
[`compose.yml`](deploy/compose.yml). Without the variable it is on, as upstream has it and as its
tests expect.

- Off means: the addresses answer 404 before any of their code runs (`BankConnections.paths`, one
  line at the top of `config/routes.rb`), nothing offers a connection, and no connection is synced,
  nightly or on a schedule. Prices and exchange rates are separate and go on.
- A new account opens its form at once: the step that asked «by hand or through a bank» had one answer
  left.
- To connect a bank: `BANK_CONNECTIONS_ENABLED=true` in `.env` on the NAS, then `docker compose up -d`.
- After an upstream merge `test/integration/bank_connections_test.rb` fails if a new connection has an
  address the switch does not close, or if the switch closes something else.

### AI switched off

The owner does not use the assistant and does not plan to (2026-12-27): for an analysis they hand the
data over themselves, so exports stay. About 33 thousand lines more, closed the same way:
`AI_ENABLED`, `false` in [`compose.yml`](deploy/compose.yml), on without the variable. Both switches
are a `FeatureSwitch`.

- Off means: no provider is built even if a key is set (`Provider::Registry`, `Ai::Config.current`,
  `Assistant::External`), so nothing can be sent, by a page or by a job. The chat, its panel and tab,
  the assistant's settings, the filter «AI», «clear AI cache» and the AI tab of System Health are gone.
- Closed as well: the MCP server and the sign-in only its clients use (`/register`,
  `/.well-known/oauth-*`). `/oauth/*` and API keys stay, for the phone app and quick entries.
- Not closed: the classifier of categories and the matcher of merchants, which count words on this
  server; PDF bank statements are no longer offered for import, because only AI reads them.
- A guest, whose pages are a chat and little else, gets the usual pages instead.
- To bring it back: `AI_ENABLED=true` in `.env` on the NAS, then `docker compose up -d`.
- After an upstream merge `test/integration/ai_features_test.rb` fails if a new AI address is left open.

## Core changes

Upstream files changed by the fork, kept short on purpose. Update with every feature.

| File | Why |
| --- | --- |
| `app/controllers/application_controller.rb`, `app/controllers/api/v1/base_controller.rb` | `start_session_for_scripts`: a page opened without a session can run its scripts; skipped for the API. Drop both at the next merge: upstream has its own fix (#6144) |
| `config/routes.rb` | two lines in `api/v1`: `quick_entries` (feature 4), `bank_notifications` (feature 11); `phone_messages` (feature 11) |
| `app/controllers/transactions_controller.rb`, `app/helpers/transactions_helper.rb`, `test/controllers/transactions_controller_test.rb` | a typed operation remembers who typed it; that bookkeeping is not shown among its details; payments without an amount (feature 11) |
| `lib/active_record_encryption_config.rb`, `test/lib/tasks/security_backfill_test.rb` | the messages of the phone among the encrypted fields, version one higher than upstream's: when a merge brings a new number, take a higher one still (feature 11) |
| `app/views/transactions/` (`_list`, `_form`), `app/models/user.rb`, `app/helpers/settings_helper.rb`, `app/views/settings/_settings_nav.html.erb`, `db/schema.rb` | payments without an amount over the list, the messages of the phone in Settings (feature 11) |
| `config/routes.rb`, `app/models/{family,family/syncer,provider/factory}.rb`, `app/jobs/sync_{hourly,scheduled_items}_job.rb`, `app/controllers/accounts_controller.rb`, `app/helpers/settings_helper.rb`, `app/views/settings/_settings_nav.html.erb`, `app/views/accounts/_account.html.erb`, `app/views/{credit_cards,cryptos,depositories,investments,loans}/new.html.erb` | a line or two each: they ask `BankConnections.enabled?` ([bank connections](#bank-connections-switched-off)) |
| `app/models/provider/registry.rb`, `app/models/ai/config.rb`, `app/models/assistant/external.rb`, `app/models/{user,family/ai_settings}.rb`, `app/controllers/admin/system_health_controller.rb`, `app/helpers/{settings,transactions}_helper.rb`, `app/views/{settings/_settings_nav,settings/hostings/show,rules/index,onboardings/tools,admin/system_health/show}.html.erb` | a line or two each: they ask `AiFeatures.enabled?` ([AI](#ai-switched-off)) |
| `app/controllers/oauth/authorizations_controller.rb`, `app/controllers/{lunchflow,mercury}_items_controller.rb`, their tests | two weak places found by CodeQL on 2026-12-26: consent for another app needs the form's own token, and the Cancel link stays on this site. Drop ours when upstream has its own |
| `.github/workflows/family-image.yml` | a new file, but in an upstream folder: GitHub reads workflows only from there |
| `Gemfile`, `Gemfile.lock`, `.bundler-audit.yml` | upstream's own security updates taken early, and one line of ours: `psych` ([library check](#library-check)). On a merge conflict take upstream's files, put the `psych` line back and run `bundle lock` |
| `Dockerfile` | `BUILD_COMMIT_SHA` is set at the end of the last stage, not in `base`: there it changed with every commit and the gems were installed anew each time. On a merge conflict keep it after the last `COPY` |
| `test/models/background_job_health_test.rb` | one `require`: it leaned on another test file to load the class, which four test jobs keep apart |
| `app/controllers/transactions_controller.rb`, `app/views/transactions/index.html.erb`, `config/routes.rb` | phones get their own form and «+» (complaints): one `include`, the launcher instead of the button, `resources :phone_entry_names` |
| `app/javascript/application.js` | free text typed into a combobox survives closing it before the server answers; whatever is typed opens its suggestions, not only Latin letters (complaints) |
| `app/javascript/application.js`, `config/application.rb`, `app/views/layouts/shared/_htmldoc.html.erb` | seven imports, one middleware, the dimming of whatever is pressed, the templates of the connection message and of the opening window, the height of the page before the scripts have set it (speed) |
| `app/controllers/transactions_controller.rb`, `app/controllers/recurring_occurrences_controller.rb` | include `InstantSaves` (speed) |
| `app/views/transactions/_transaction.html.erb`, `transactions/show.html.erb` | data attributes for the instant window and deleting (speed) |
| `app/views/layouts/shared/_nav_item.html.erb` | the look of the current item hangs on `aria-current`, so that the browser can move it; its two marks (`data-nav-mark`) are layers of their own, which slide (speed) |
| `app/views/transactions/_transaction.html.erb` | the pressed row (speed) |
| `app/views/entries/_protection_indicator.html.erb`, `app/views/transactions/` (`_transaction`, `show`), `app/views/trades/` (`_trade`, `show`) | protection from sync: only on connected accounts, under «Ещё», no lock in the rows (complaints) |
| `app/controllers/transactions_controller.rb`, `app/views/transactions/` (`index`, `_list`, `_empty_period`, `filters/show`, `periods/*`, `searches/*`) | the frame of the list, its parts in place of pages, one database transaction for a new operation (speed) |
| `app/views/layouts/application.html.erb`, `app/helpers/accounts_helper.rb`, `app/views/accounts/_accountable_group.html.erb`, `app/javascript/controllers/app_layout_controller.js`, `app/controllers/application_controller.rb`, `config/routes.rb` | a phone loads the panel of accounts when it is opened (speed) |
| `app/javascript/controllers/{sync_toast,bulk_select,checkbox_toggle}_controller.js` | a sync refreshes the list alone, rows loaded later can be selected (speed) |
| `app/models/series.rb`, `test/models/series_test.rb`, `app/components/UI/account/chart.html.erb` | `chart_json`, the points without what the chart does not read (speed) |
| `app/views/layouts/shared/_head.html.erb` | two lines: the check of a failed start, the tap on «+» made before the scripts are there (complaints) |
| `app/views/layouts/_dark_mode_check.html.erb`, `app/javascript/controllers/theme_controller.js` | the system theme is asked of the system (complaints) |
| `test/controllers/{transactions,accounts}_controller_test.rb`, `test/system/transactions_test.rb` | parts of the list in place of pages; filters go without a page load (speed) |
| `app/controllers/pages_controller.rb` | `/` leads to «Операции»; the code that builds the dashboard, its views and the settings behind it stay in place unused, so that merges don't conflict (feature 8) |
| `app/controllers/{transactions,transaction_categories}_controller.rb`, `app/views/rules/_category_rule_cta.html.erb`, `app/views/shared/notifications/_cta.html.erb`, `config/locales/views/settings/preferences/en.yml`, their tests and `test/system/category_rule_prompt_test.rb` | a picked category is learned instead of offering a rule; `Transaction::Ruleable` and its test are removed, the texts of the old prompt and `rule_prompt_settings` stay unused (feature 3) |
| `app/models/rule/layout.rb`, `config/routes.rb`, `db/schema.rb` | `place_before_rule!`, one route, one column of `rules` (feature 3) |
| `app/views/rules/_form.html.erb`, `app/views/rule/conditions/_condition_group.html.erb` | one class each: the rows wrap, or the window of a rule is wider than a phone (complaints) |
| `app/views/layouts/application.html.erb` | budgets, goals and Home left out of the menus; sticky top bar on phones (features 1, 8) |
| `app/helpers/application_helper.rb` | the portfolio is in the bottom bar too (feature 8) |
| `app/views/layouts/shared/_breadcrumbs.html.erb` | one line: no «Home» in front (feature 8) |
| `app/views/settings/appearances/show.html.erb` | no switch for two columns on the dashboard (feature 8) |
| `app/views/layouts/shared/_head.html.erb` | no `black-translucent` status bar, which iOS blurs (feature 1) |
| `app/controllers/{insights,pages}_controller.rb`, `app/models/assistant.rb`, `app/views/settings/{preferences,ai_prompts}/show.html.erb`, `app/views/layouts/application.html.erb` | insights taken out (notifications) |
| `test/controllers/insights_controller_test.rb` | our own test in place of upstream's; on a merge conflict keep ours (notifications) |
| `test/models/assistant_test.rb`, `test/controllers/{pages_controller,settings/preferences_controller,settings/ai_prompts_controller}_test.rb`, `test/integration/mixed_currency_test.rb`, `test/system/web_push_notifications_test.rb` | they expect no insights (notifications) |
| `test/controllers/pages_controller_test.rb`, `test/system/{chart_touch,chart_sidebar_resize,sortable_list,period_picker_back,cash_flow}_test.rb`, `test/application_system_test_case.rb` | no home page: tests of its widgets are removed (in `test/system` also `dashboard_{customize,cashflow_donut,chart_drag_select}_test.rb`), those of what other pages share open Reports or an account. Many other tests only visit another page than `/` (feature 8) |
| `test/controllers/cash_flow_preview_test.rb`, `test/integration/content_security_policy_test.rb` | they expect only the old chart; upstream's `cash_flow_{group_by,preview_opt_in,sort}_test.rb` in `test/system` are removed, since they open the experimental one |
| `app/views/layouts/settings.html.erb` | the same sticky top bar (feature 1) |
| `app/components/DS/dialog.{rb,html.erb}` | on phones a sheet reaches the bottom edge (feature 1) |
| `app/views/reports/_summary_dashboard.html.erb`, `app/controllers/reports_controller.rb` | no budget card for a month without a budget (feature 1) |
| `app/controllers/rules_controller.rb`, `app/models/rule.rb`, `app/models/rule_import.rb` | one line each: new rules apply immediately (feature 3) |
| `test/controllers/budgets_controller_test.rb` | one assertion about the budgets menu entry removed (feature 1) |
| `app/models/recurring_transaction.rb` | includes `Automation`; `known_names` leaves out a learned «Без названия», the name of every payment whose shop the bank did not tell (feature 5) |
| `app/models/recurring_transaction/allocator.rb` | one condition: linking an operation without a name by hand teaches the bill no name (feature 5) |
| `app/models/recurring_transaction/{declared_bill,identifier,price_change_detector}.rb` | a new bill takes a type and the two switches; detection leaves automatically recorded bills alone (feature 5) |
| `app/controllers/recurring_transactions_controller.rb`, `app/views/recurring_transactions/_form.html.erb`, `app/helpers/bills_helper.rb` | the switches and the type in the form, a note in the list (feature 5) |
| `app/views/transactions/_mark_recurring.html.erb`, `config/locales/views/transactions/ru.yml` | one button instead of two, shorter texts for it and for «Не учитывать в отчётах» (feature 5, complaints) |
| `app/views/transactions/show.html.erb`, `app/views/transactions/_notes.html.erb` | the short operation window, on a phone with the fields of `phone_entries/_recorded`; on a merge conflict keep ours and port what upstream added (complaints) |
| `app/views/transactions/_attachments.html.erb` | one button that sends the chosen files at once, the files in sight; upstream's `attachment_upload_controller.js` stays unused (complaints) |
| `app/controllers/transactions_controller.rb`, `app/helpers/transactions_helper.rb`, `app/views/transactions/_transaction.html.erb` | one line each: what the phone's window has in place of the header, and the amount it opens with (complaints) |
| `app/javascript/controllers/transaction_form_controller.js` | the rate of a recorded operation on a phone, saved by itself: `recorded` and what goes with it (complaints) |
| `test/system/transaction_drawer_rule_changes_test.rb`, `test/system/convert_to_trade_test.rb` | they open the sections that moved (complaints) |
| `app/controllers/bills_controller.rb`, `app/views/bills/{paycheck,_paycheck_item}.html.erb` | one list and the window of a payment instead of the four views and the drawer; the header of the income plan (feature 5) |
| `test/controllers/bills_controller_test.rb`, `test/system/{bills_mobile,bill_drawer,bill_menu_position,find_my_bills,declare_and_pay_bill,recurring_transaction_frequency,privacy_mode}_test.rb`, `test/controllers/recurring_transactions_controller_test.rb` | follow the new page; tests of the removed parts are deleted, ours are in `bills_list_test.rb` and `test/models/bills` (feature 5) |
| `app/components/DS/sparkline.rb` | `from_lowest`: a curve of amounts that differ by little (feature 5) |
| `app/models/web_push/client.rb`, `app/views/pwa/service-worker.js` | a longer lifetime for reminders; a tap opens `/bills` (feature 5) |
| `config/schedule.yml` | one entry added, `recurring_automation` (feature 5), and one removed, `generate_insights` (notifications) |
| `test/javascript/web_push_service_worker_test.mjs` | one test for the same link (feature 5) |
| `config/routes.rb` | `resources :trips` with its collection (feature 7), the answers in a payment's window (feature 5) |
| `db/schema.rb` | the `trips` table and the schema version, from the fork's own migration; on a merge conflict keep upstream's version line if it is later (feature 7) |
| `app/models/family.rb` | one line: `has_many :trips` (feature 7) |
| `app/models/tag.rb` | the order of tags: trips first, the latest on top (feature 7) |
| `app/controllers/transactions_controller.rb` | two lines: the trip's currency in a new form, the trip's tag on a new operation (feature 7) |
| `app/views/reports/index.html.erb` | the link to trips beside the print button (feature 7) |
| `app/views/portfolios/_holdings.html.erb` | on phones a list instead of the table (feature 6) |
| `app/views/reports/{index,_summary_dashboard,_breakdown_table,_transactions_breakdown,_trends_insights,_period_picker}.html.erb` | the short header and summary, phone lists, Russian months in the picker; the table of months moved out into `_months_table` (feature 8) |
| `app/views/shared/_reorderable_sections.html.erb` | `view_key`: a section whose title row has the choice of its view (feature 8) |
| `app/controllers/reports_controller.rb` | the period compared with, month names, the sections from Home, refunds, the build in the key of the cached body (on 2026-12-26 a forgotten version number kept showing the old page after an update), months of a category in the breakdown (feature 8) |
| `app/javascript/controllers/row_expander_controller.js` | an open detail row can stand in for other rows (feature 8) |
| `app/models/income_statement.rb`, `app/models/income_statement/{daily_expense_totals,spending_comparison}.rb` | income by day and category; the length of «normal» is a parameter (feature 8) |
| `app/javascript/controllers/{spending,sankey,bar}_chart_controller.js` | amounts written in the language of the app, whole in the cash flow, without the currency on the axis (feature 8) |
| `app/views/reports/{_net_worth,_investment_performance}.html.erb` | one row of figures instead of cards (feature 8) |
| `app/components/DS/pill.rb` | `render?`: no «Preview» badge; `PREVIEW_LABELS` lists the texts it goes by, add a new one there (feature 8) |
| `test/components/DS/pill_test.rb` | one test for it (feature 8) |
| `test/system/reports_categories_test.rb` | replaces upstream's `reports_spending_vs_normal_test.rb`. The partials `_spending_vs_normal`, `_biggest_expenses*` and `_investment_flows` and the treemap controller stay in place unused, so that merges don't conflict (feature 8) |
| `app/models/user.rb` | one line: the default order of report sections (feature 8) |
| `app/assets/tailwind/privacy-mode.css` | dots instead of blur, in the colour of the amount they hide and level with a plus or a minus (owner, 2026-12-26): so `privacy-sensitive` goes on the very element that has the colour, which `privacy_mode_test.rb` checks on every page; the blank font in it comes from [`blank_font.py`](tools/blank_font.py) (privacy mode) |
| views and components with `privacy-open` | what privacy mode leaves readable: spending, bills, trips, shares, the shape of charts; not the amounts by category in Reports, nor how far they are from normal, nor what went into vehicles and investments, there and in «Операции», where other transfers stay readable (owner, 2026-12-26). An amount that can be money coming in or such a transfer calls `privacy_open_for`, `privacy_open_for_transfer` or `privacy_open_for_series` ([`privacy_helper.rb`](../app/helpers/privacy_helper.rb)) instead of the bare class. On a merge conflict take upstream's line and add the class or the call again; new `privacy-sensitive` places are hidden by default (privacy mode) |
| `app/javascript/controllers/{goal_projection,loan_payoff,multi_series,preview_sankey,sankey}_chart_controller.js` | `privacy-amount` on the amounts drawn in a chart (privacy mode) |
| `app/components/UI/account/balance_reconciliation.html.erb`, `app/views/investments/_value_tooltip.html.erb`, `app/views/shared/_trend_change.html.erb` | balances privacy mode did not cover; beside a total only the amount of a change is hidden (privacy mode) |
| `app/javascript/controllers/time_series_chart_controller.js` | axis dates come from the server, in the family's format (feature 8) |
| `config/locales/views/reports/ru.yml` | three shorter headings in the summary (feature 8) |
| `config/locales/views/imports/ru.yml`, `config/locales/views/settings/appearances/ru.yml` | «К операциям» instead of «Назад к панели», nothing about the dashboard in the settings (feature 8) |
| `test/controllers/reports_controller_test.rb`, `test/system/reports_test.rb`, `test/models/user_test.rb` | follow the changes above (feature 8); `test/system/reports_category_trend_test.rb` is gone with its chart |
| `app/views/splits/new.html.erb` | parts of a split start with the operation's tags (feature 7) |
| `app/models/transfer.rb` | one line: includes `WholeDeletion`, which deletes a transfer with both its operations (complaints) |
| `config/routes.rb` | one line: `resource :deletion` in `transfers` (complaints) |
| `app/views/transfers/show.html.erb` | the delete row replaced by our «Unlink» and «Delete transfer» rows, two rows moved to partials (complaints); the payments a transfer is linked to, which `transactions/show` has in `bills/_operation_payments` too (feature 5) |
| `app/controllers/concerns/entryable_resource.rb`, `app/controllers/transactions/bulk_deletions_controller.rb` | deleting one half of a transfer deletes the other (complaints) |
| `app/controllers/cryptos_controller.rb`, `app/views/cryptos/_form.html.erb`, `app/views/accounts/_form.html.erb` | a crypto account opens with BTC and its price instead of a balance (feature 6) |
| `app/controllers/transfers_controller.rb`, `app/views/transfers/_form.html.erb` | the BTC bought with a transfer (feature 6); the phone's window, the remark on a refused transfer, the accounts from `transfers/_accounts`, the changes of a recorded one (complaints) |
| `app/views/transfers/update.turbo_stream.erb`, `app/helpers/styled_form_builder.rb` | the parts of the phone's window drawn again after a change; a select can be disabled (complaints) |
| `app/javascript/controllers/transfer_form_controller.js`, `app/javascript/controllers/select_controller.js` | the accounts of a transfer: swapped, and the one chosen left out of the other list (complaints) |
| `app/models/investment_statement.rb` | the cost of a holding in a method of its own, which `InCurrency` overrides (feature 6) |
| `app/controllers/{portfolios,accounts}_controller.rb`, `app/views/portfolios/{show,_holdings,_holding_positions,_accounts}.html.erb`, `app/views/accounts/_balance_card.html.erb` | the overview, the currency menu, amounts in the picked currency (feature 6) |
| `app/components/UI/account/chart.{rb,html.erb}`, `app/models/account/chartable.rb`, `app/models/balance/linked_investment_series_normalizer.rb` | an investment account's chart in the picked currency (feature 6) |
| `app/views/{holdings/index,accounts/show/_activity,rules/index}.html.erb`, `app/components/UI/account/activity_feed.html.erb` | equal gaps around the button in the corner: a padding class each (complaints) |
| `app/controllers/{portfolios,accounts}_controller.rb`, `app/helpers/portfolios_helper.rb`, `app/views/portfolios/show.html.erb`, `app/views/accounts/show.html.erb`, `app/components/UI/{account_page,account/chart}.{rb,html.erb}`, `app/components/UI/account/activity_feed.html.erb` | the period chosen as in Reports; without a `period_selection` the chart shows upstream's list, as for loans (feature 6) |
| `test/controllers/{portfolios_controller,accounts_controller,concerns/periodable}_test.rb`, `test/components/UI/account/chart_test.rb`, `test/system/{period_picker_back,account_chart_drag_select,chart_touch}_test.rb` | they pick the period the new way; `periodable_test` goes through a loan (feature 6) |
| `app/models/market_data_importer.rb` | one line: the rates of picked currencies (feature 6) |
| `test/controllers/portfolios_controller_test.rb` | the overview, the period picker and the number of queries (feature 6) |
| `design/tokens/sure.tokens.json`, `app/assets/tailwind/sure-design-system/_generated.css`, `mobile/lib/theme/sure_tokens.dart` | the motion tokens, see [DESIGN.md](DESIGN.md). The last two are generated: on a merge conflict settle the first and generate them again (complaints) |
| `app/javascript/controllers/color_icon_picker_controller.js`, `app/views/categories/_form.html.erb` | the slide of the phone's screen is timed by them (complaints) |
| `app/models/vehicle.rb`, `app/controllers/vehicles_controller.rb`, `app/views/vehicles/` (`_form`, `tabs/_overview`), `app/controllers/concerns/accountable_resource.rb` | the purchase and the depreciation; `finish_creating`, a hook after a new account is saved (feature 10) |
| `app/models/balance/{base,forward}_calculator.rb`, `app/models/account.rb` | transfers count in a vehicle's value, which also falls by its depreciation up to today (feature 10) |
| `app/models/transfer.rb`, `app/models/transfer/editor.rb` | one line each: a transfer that bought a vehicle (feature 10) |
| `app/components/DS/select.{rb,html.erb}` | items may stand under the name of their `group` (feature 10) |
| `app/views/accounts/_form.html.erb` | its last fields moved to `accounts/_form_details`, which the phone's window of a vehicle has too (feature 10) |
| `config/locales/views/vehicles/ru.yml` | short names of the units, which were cut off (feature 10) |
| `app/models/family/data_importer.rb` | the depreciation and the purchase of a restored vehicle (feature 10) |
| `CLAUDE.md` | one line: the way to DESIGN.md (complaints) |
| `docs/api/openapi.yaml` | regenerated for the same endpoint (feature 4); on a merge conflict regenerate, do not merge by hand |

## Owner's complaints to work on

Collected 2026-12-22; the owner wants the other features first.

- Categories are somewhat chaotic. The owner needs main categories with subcategories, to see what
  share of spending each area takes (2026-12-22). Money Lover's export drops its main categories,
  so everything arrived flat. Sure has two levels and already rolls subcategories up in charts and
  reports: no code needed, only the structure. The proposed mapping (77 → 13 groups) is in
  `family/private/category_groups.json`, settled point by point with the owner. Investments
  become a transfer, not spending (agreed). `family/private/sure-categories.csv` puts the existing
  categories under the 13 groups through Sure's own category import (tested locally with all 77
  names, twice in a row); it merges and moves no operations, that is step 3 of feature 9.
- Trips and categories (owner, 2026-12-22): «food on trips» and «transport on trips» existed only
  for lack of a trip mode, so they go into the ordinary categories, and a trip is a separate mark
  on operations of any category. Analysis must show what each trip cost. When correcting the history, mark
  operations from the old travel categories first, or the information is lost; their dates group
  into past trips. There is only one «Жилье» in Money Lover, under travel, so all of
  its rows are trips.
- Bikes: the two old categories are mixed up, so the split is by amount. Under 60 zł is «Аренда
  авто и велосипедов» (transport), the rest is bikes and gear (sport).
- Food has a third kind between groceries and cafés, «Перекусы и пекарни» (bakeries, takeaway).
  Convenience shops stay in groceries; the owner moves single payments by hand. Older operations carry no
  merchant, so only those since May 2026 can be split.
- «Кэмпинг» holds gear, not places to stay, so it goes under leisure, not trips.
- Declined for now (2026-12-22): search words for a category («парикмахерская» finds «Услуги»). The
  pickers filter by name only. Needs a text column on `categories`, a field in the category form
  and the words added to `data-filter-name` in the pickers. The old Money Lover names can fill it.
  Until then a longer name does the job («Услуги: парикмахерская, ногти»).
- Tags: not happy with them as they are; ask what exactly before designing.
- Entering an operation on a phone (owner, 2026-12-23: impossible, to be reworked as a whole):
  - the name was erased when «OK» was tapped before the suggestions had arrived, on a slow network
    nearly always. Fixed the same day in `app/javascript/application.js`;
  - a form of its own for phones, scope agreed and built 2026-12-23 (`PhoneEntryForm`,
    `app/views/phone_entries/`). The «+» stands over the list in «Операции» only. A tap on it opens the window with the amount focused, so the keyboard
    comes at once. iOS allows that only within the tap, so the form lies ready in the page;
  - under the amount an optional name with past names as buttons, then the seven categories used
    most in 90 days (income has its own) and «Все», then the day; the rest is under «Ещё»;
  - «Все» opens a screen of its own with the whole list and the search at the bottom (owner,
    2026-12-23: the dropdown was awkward). A category chosen there stands before «Все», in the place of
    the seventh;
  - without a name the operation is called by its category and merchant, or «Расход» / «Доход»;
  - phones are told by the browser's user agent, computers and tablets keep the usual form;
  - owner's iPhone, 2026-12-23: the keyboard opens and covers nothing. «Ещё» peeked out and the tiles
    were flat, so the tiles now take the height left above the keyboard, up to a square, and «Ещё»
    waits for the keyboard to close. The row of words above the keyboard is turned off for the name
    (`autocorrect`, `spellcheck`, `writingsuggestions`): to verify on the iPhone. The row with the
    arrows cannot be turned off by a page.
- Type and category said the same twice (owner, 2026-12-23): «Зарплата» stood among spending, food
  among income. The type stays, categories follow it (`Category::Sides`):
  - most operations of a category tell its side, nobody sets it; a category without operations
    counts for both. Only the order of lists depends on it, never a recorded amount;
  - a category only transfers use («Взносы в инвестиции», set by the app itself) has a list of its own,
    the last one: the form of a transfer asks for no category (owner, 2026-12-23);
  - the tiles of the phone form: room left by the categories of the last 90 days is filled with the
    others of the type, so income shows «Премия» and «Прочие поступления» too (owner, 2026-12-23);
  - in the forms, the operation window and the menu of the list the chosen side comes first, the
    others stand under headings. The page of categories has a list for each;
  - in a new operation a category of income switches the type to income, before saving and in
    sight; another category takes that back. A type chosen by hand stays: income in a category of
    spending is a refund;
  - in a recorded operation a category never changes the type (owner's worry about old operations).
- The app feels slow on a phone (owner, 2026-12-24). Measured on the NAS from the home network: a
  page is ready in 0.2–0.55 s, Cloudflare adds about 35 ms, but nothing on the screen answered the
  finger meanwhile, and a save that failed said nothing. Three steps, the first two agreed and built:
  1. an answer to every tap (`tap_feedback.js`), a message with «Повторить» or «Войти» when a save or
     an opening fails (`connection_errors.js`), the app's files kept for a year (`AssetCacheControl`).
     To verify on the iPhone: the pressed state, and rows not flashing while the list is scrolled.
     To verify after the update: `max-age=31536000` on a file that changed, and the message once a
     real Access session is over;
  2. actions shown before the server answers. The page is refreshed once afterwards, when nothing is
     open over it, so the totals of a day and a month wait for the server.
     - The «+» closes at once and the operation stands in the list, pale. Until the server has it, it
       is kept in this phone's localStorage (`pending_entries.js`), and is sent again when the app
       opens, comes to the front or gets its connection back. Another device does not see it till
       then. The form's idempotency key keeps it from being recorded twice.
     - Deleting (after the question) goes past Turbo (`instant_saves.js`),
       the server answers them with a status alone (`InstantSaves`). Failed, the row comes back.
     - The category stays with Turbo and is only painted beforehand (`instant_category.js`).
     - The operation window opens from the row and is filled in place (`opening_window.js`).
       Transfers and bills open as before.
     - No answer in 15 seconds counts as a failure, for these quick requests only.
     To verify on the iPhone: the movements, and an operation entered in flight mode;
  3. lighter pages (scope approved 2026-12-24):
     - the page carries only the light part of the phone form: the amount and the frequent
       categories. All the categories and «Ещё» are taken once, after the page is shown, and kept
       while the app is open (`phone_entry_rest.js`);
     - a phone gets the panel of accounts when it is opened (`AccountsPanelsController`), not twice
       with every page. A computer gets it as before;
     - another month, a filter or a search replaces only the frame `operations`;
     - no page numbers: the list goes on as it is scrolled, 20 operations at first, then 50 at a time
       (`Transaction::ListChunk`, `endless_list_controller.js`). A part never divides a day, whose
       heading counts and sums up what is under it. A refresh asks for the days already shown
       (`list_depth.js`), so the list does not jump. On a computer too;
     - on a phone a sync or a save refreshes the list alone;
     - a new operation is written in one database transaction.
     - the chart of the portfolio, and that of an account: writing out the points was the dearest part,
       four amounts a point where two are shown. Now only what the chart reads is written
       (`Series#chart_json`); the picture and the tooltips are the same. Fewer points were tried on paper
       and dropped: one a week moves the line of a year by up to 7 pixels, in a lively market by 18.
  4. movement (`page_motion.js`, tried by the owner on the iPhone 2026-12-25): the mark of the open tab
     slides to the tapped one; the page dims while the next one is awaited, and the tiles of that one
     appear one after another from top to bottom. It holds no page back, goes on over the bodies Turbo
     swaps, and stays still for those who asked for less motion. Tiles are found by their look, so a new
     page needs nothing for it. A thing that floats over the page (class `fixed`) appears apart.
- A light screen on a dark phone, otherwise as always, that answers to nothing until the app is closed
  (owner, 2026-12-25). The live version drawn with its styles but without its scripts looks exactly so:
  only a script set the theme. First guess: the theme is asked of the system before the scripts start,
  and a page that did not start in 10 seconds, or got an error for a file, loads itself again
  (`layouts/_failed_start_check`). It came back the same day, with a working bottom bar, and gave the
  cause: the scripts of a page run by a nonce, the id of the session, and a person signed in but without
  the session cookie got an empty one, so the browser refused every script, the two guards above too.
  The next page had a session and worked. Seen in Chrome with the cookie removed; that iOS is what drops
  it is likely, not proven. Now a page gets a session before it is drawn (`start_session_for_scripts`).
  Upstream fixed the same on 2026-12-05 in the nonce generator itself (we-promise/sure#6144), after our
  last merge: at the next one take theirs and drop `start_session_for_scripts`, keep the browser test.
- On the first start after an update «+» only dimmed, a second tap opened the form (owner, 2026-12-26). The page is seen seconds before
  its 245 scripts are there. Turbo took the tap while the controllers that open a window were missing, or
  the browser followed the link itself; both seen in Chrome, on a slowed network or with files held back,
  not on the iPhone. Now what «+» needs comes together with Turbo (`first_tap.js`), a tap made earlier is
  kept and made again (`layouts/_early_tap`; the keyboard then waits for a tap on the amount), and a
  page that did not get one of its controllers loads itself again.
- The operation window (the sheet that opens from the bottom on a tap) was overloaded. Shortened
  2026-12-23, scope from the owner: name, date, type, amount and category in sight, everything else
  under one «Ещё», «Удалить» at the bottom.
  - Tags, notes and files move out of «Ещё» once they hold something. The owner rarely writes
    notes and uses the merchant only to clarify: Apple Pay puts the shop into the name.
  - Splitting and matching a transfer are gone from the window; the category menu in the list
    has both.
  - «Исключить» is now «Не учитывать в статистике», in the category menu too (see feature 8).
    «Разовая» did nearly the same (Reports still list it among the biggest expenses), so it shows
    only where it is already on.
  - The account, which cannot be changed there, shows only when there are several active ones.
  - 2026-12-25, asked for by the owner: «Защищено от синхронизации» came up after any edit by hand,
    also where nothing syncs. It now shows only on accounts with a bank connection, under «Ещё»
    (under «Настройки» for a trade), and the rows of the lists lost their lock.
  - 2026-12-25, asked for by the owner: on a phone the window is laid out as the form of a new
    operation (`phone_entries/_recorded`): the type, a large amount, the name, the tiles of
    categories with «Все», the day. The tiles and the days are the same partials in both.
    - It still saves every field by itself, so «Готово» in the place of «Добавить» only closes it,
      beside «Удалить».
    - The type never follows the category, and a second tap on the chosen category does not take
      it away; «Без категории» is in «Все».
    - Everything on a computer keeps the usual window; recorded transfers did until 2026-12-26.
    - Since the evening of 2026-12-25 (owner: changing an operation must not differ from entering one)
      both windows are drawn by one partial, `phone_entries/_fields`, so a fix reaches both. With it the
      window of a recorded operation got the screen of currencies, past names and the exchange rate,
      which is saved again when the currency or the day changes: the old one would spoil the balance.
  - 2026-12-25, asked for by the owner: a chosen category hardly differed from the others. It is now
    filled with its colour, with the icon and the name in white (black in the dark theme); a thick
    border was the other choice. `TintHelper` does it, so the menus of categories and tags follow.
  - 2026-12-25, asked for by the owner: what is found on the screens of categories and currencies
    stands right over the search, not at the top. It was out of sight on the iPhone because the window
    kept its full height under the keyboard: `innerHeight` shrinks in Safari along with the visual
    viewport, so the page is now measured by its root. Checked in the simulator, iOS 26.5.
  - 2026-12-26, asked for by the owner: the window still loading was a few pixels off the loaded one.
    It had markup of its own, with text where the other has fields, and Safari gives a field of that
    size a taller line. It is now made of the same partials (`phone_entries/_opening`), and the row
    says whether there will be notes, tags or marks (`phone_opening_data`). Not foreseen, so they
    still push the rest down as they come: attachments, where the category came from, a possible
    duplicate, the parts of a split, the exchange rate.
  - 2026-12-31, asked for by the owner: «Вложения» was a second fold inside «Ещё», with a frame to
    choose a file and a button to send it. Now one button, «Прикрепить файл», opens the choice of files
    and sends what was chosen (`transactions/_attachments`, `attachment_picker_controller`); the files
    are listed without a fold. What stood below it as loose text with small buttons is now of the same
    kind, picked by the owner from two mock-ups: wide buttons and, for a state, a field or a switch as
    tall (`transactions/_switch`), without explanations. «Сделать регулярным» gives way to the payment
    the operation is linked to. The same in the window of a transfer.
    Asked for after it: a button in a frame has equal gaps at its edges, everywhere (measured on the
    main pages; the rule is in DESIGN.md).
  - 2026-12-26, asked for by the owner: the window jumped as the keyboard came, and the operations
    showed under the button. Safari tells of the keyboard once, so the way there is a transition of the
    panel's height, the tiles, the gaps and «Ещё», all of 300 ms (`PhoneEntriesHelper::MOTION`); the
    space around the keyboard is painted. The same for spending, income and both windows.
  - 2026-12-26, asked for by the owner: «Перевод» looked nothing like «Расход» and «Доход» beside it. On
    a phone a new transfer now has their window (`phone_entries/_transfer`): the large amount, in the
    currency of the account it leaves, «Откуда» and «Куда» in the place of the name and the tiles, the
    days, fees and tags under «Ещё». The amount and the day stay when the type is changed.
    - An account chosen on one side is not offered on the other, and a button swaps the two
      (`transfers/_accounts`, on a computer too). Without an account its list opens; it was a 404.
    - A transfer the model refuses comes back with a remark; it was an error page.
  - 2026-12-26, chosen by the owner: a recorded transfer has that window too (`phone_entries/_recorded_transfer`),
    and its accounts, day, amount and rate can be changed there. They were fixed before. `Transfer::Editor`
    keeps the rest in step: the names given by the app, the fees, whether it counts as a contribution, the
    BTC bought with it, the balances of the accounts it left.
    - The rate stays as it was until the currencies change; a swap turns it round. The amount and the fees
      keep their numbers and take the currency of the new account. Asked for by the owner: each fee shows
      the sign of that currency (`transfers/_fees`, in the form on a computer too).
    - What came from a bank or belongs to a split keeps its accounts, day and amount. A suggested match
      keeps the usual window, which compares its two sides.
    - The page behind is loaded anew as the window closes, so the row stands under its new day.
  - 2026-12-27, reported by the owner with a recording: after a round of the tabs a tap on «+» only dimmed
    the page for half a second, or opened the operation under the button. The button shrinks as the
    finger lets go, and Safari gives the tap to what is there when it comes: 40 ms later as a rule, about
    60 ms for the first tap on a new page, more on the phone. An unseen area of the button's size now
    lies under it and opens the window too. Seen before and after in the simulator, iOS 26.5.

## Open questions

1. **Preview flag:** Bills and some reports are preview-gated per user; turn the flag on for both
   users or un-gate in the fork.

## Not doing

Budgets and savings goals, bank sync, Money Lover-style wallets, native iOS app.
Debts and loans not now, but the model must allow them later.

## To verify on the running instance

- Reports and the per-transaction exchange rate.
- Recurring matching for manual and API entries.
- Mobile UX on the owner's iPhone (PWA, Access login, drawer editing): first look done,
  see feature 1 for the two layout fixes; Access re-login frequency still to watch.
