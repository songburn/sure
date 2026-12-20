# Family budget on Sure: project plan

A private fork of [Sure](https://github.com/we-promise/sure) (AGPL-3.0) that replaces Money Lover
for one family: two users, one shared money pot, PLN as the main currency, a home-screen PWA on
iPhone. This file is the living plan: update it as decisions are made and features land.

Last updated: 2026-12-20.

## Ground rules

- **Small core diff.** New things go into their own models, controllers, views and locale files.
  Edits to upstream files stay small and are listed in [Core changes](#core-changes), so merges
  from upstream stay painless.
- **Reuse first.** Before each feature, check Sure and its open PRs; take what exists.
- **Fork-only files** live under `family/` (docs, deploy files) and in new files elsewhere.
- **Russian UI**, Sure's design language, mobile web fully usable.
- **One feature at a time.** After each feature the owner reviews it; only then the next one.
- **No push** without the owner's approval; design changes need a screenshot and an explicit OK.
- Commit messages and docs in English.

## Repository layout

| Remote | What | Push |
| --- | --- | --- |
| `upstream` | `github.com/we-promise/sure`, read-only source of updates | disabled locally (`DISABLED` push URL) |
| `origin` | the owner's private repo (to be created) | only with the owner's approval |

GitHub does not allow a private fork of a public repo, so `origin` is a new private repo that
receives this history; `upstream` stays a plain remote.

- `main` is the fork. It starts at upstream's stable tag **v2026.12.9**
  (image `ghcr.io/we-promise/sure:2026.12.9`, the same digest as `:stable` on 2026-12-20).
- Feature work happens on branches off `main`, merged after review.
- **Upstream updates:** `git fetch upstream --tags`, then merge the next *stable* tag
  (date tags without a suffix, e.g. `v2026.12.20`) into `main`. Avoid merging upstream `main`
  directly: it is the alpha channel.
- Upstream uses two tag schemes; date tags (`v2026.M.D`) are the current releases, the
  `v0.7.x` tags are legacy compatibility aliases.

## Deployment

- Synology DS220+ (6 GB RAM), Docker via Container Manager, folder `/volume1/docker/family-budget`.
- Public URL `https://budget.songburn.eu` through the existing Cloudflare Tunnel; Cloudflare Access
  in front (owner and wife by email; a service token for the Shortcut).
- Phase 1 (step 2): the stock upstream image, compose in [`family/deploy`](deploy/README.md).
- Phase 2 (from the first feature on): our own image built by GitHub Actions to
  `ghcr.io/songburn/family-budget`, same pattern as Cards Editor.
- Memory budget: web ≈ 350 MB, worker ≈ 300 MB, Postgres ≤ 512 MB, Redis ≤ 128 MB, all with
  `mem_limit`; no AI threads.
- Backups: to be decided with the owner (see [Open questions](#open-questions)).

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
| Family / users | `User belongs_to :family`, roles guest/member/admin/super_admin, invitations; account owner + `AccountShare` (full_control / read_write / read_only) | No "who" on a transaction. Wife needs `full_control` on the «Семья» account to add/delete |
| API & keys | `/api/v1`, `X-Api-Key` (read / read_write) from Settings → API Keys; `POST /api/v1/transactions` with `external_id` idempotency; no rate limit when self-hosted | No card field, no exact PLN amount, category/merchant only by UUID |
| Rules | Conditions on name, amount, merchant, category, tags, notes, account; operators contains/starts/ends/regex; actions: category, tags, merchant, name, notes, exclude, Bayes and LLM categorize. Per-rule «apply immediately» runs on every create/update (UI and API) | `apply_immediately` defaults to off. Merchant condition is by id (use name rules) |
| Learning from edits | Built in: after a manual category change a CTA offers «Create rule» (prefilled with the full name) | Untranslated; condition uses the full name instead of a shorter substring |
| Multi-currency | Entry currency may differ from the account; rate at entry date; per-transaction `exchange_rate` override honoured by balances | No NBP provider (but Frankfurter v2 can serve NBP, see feature 2). Reports seem to ignore the override (one file read, to verify) |
| Recurring / subscriptions | Large «Bills» subsystem: detection from history, manual items, `bill_type` subscription, frequency, next date, `notify_days_before`, matching to transactions, ICS feed | Behind the per-user *preview* flag. Matching of manual/API entries may only run after a sync (to verify). No push reminders before renewal |
| Web push | Implemented (VAPID in Settings → Hosting, service worker handler), used for insights | Not wired to bills/subscriptions |
| Transfers | Kinds incl. `investment_contribution`; Reports section «investment flows» | Contributions count as spending by default: turn off `investment_contributions_as_spending` in Preferences |
| Investments | Account subtypes `ike`, `ikze`, `brokerage`, crypto `exchange`; trades with fee; holding lots; **FIFO or average cost per account**; realized gains from lot disposals; portfolio-level FX effect; net worth series | Realized gains converted at sale-date rate (not the Polish NBP method); no per-position price-vs-FX split; Yahoo has no `.WA`/XWAR mapping (to test); market data Mon–Fri only, so crypto has no weekend prices |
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

- Reuse: one manual account «Семья» (PLN) owned by the owner, shared with the wife as
  `full_control`; family `default_account_sharing: shared`.
- Build: **paid with** (card / cash) as a label that does not touch balances (candidates: a
  dedicated small model + select, or tags; decide with the owner).
- Deferred (owner, 2026-12-20): **who** entered a transaction. Not important now; revisit later
  (a cheap stand-in is a tag per person).
- Dropped: bulk selection on mobile (owner never uses it).
- Russian: bring in PR #4436 (or its final merged version) plus our own missing keys.
- Hide budgets and goals.
- Keep debts possible later (do not change account/transfer semantics).

### 2. Multi-currency

- Reuse: entry currency + per-transaction rate, Frankfurter provider.
- Build: pass Frankfurter v2's `providers=NBP` (env, e.g. `FRANKFURTER_PROVIDERS=NBP`); verified
  2026-12-20: EUR/PLN for 2026-12-18 = 4.4470, identical to `api.nbp.pl`. Rate of the
  transaction day.
- Build: «exact PLN amount» input that stores the implied rate, so balances use it; fix reports to
  honour the per-transaction rate (verify first; upstream issue #2417 is related).

### 3. Auto-categories via rules

- Reuse: rules, `apply_immediately`, the category-rule CTA.
- Build: default `apply_immediately` on for new rules; CTA proposes a shortened substring
  (merchant-like part of the name) and lets the user edit it; translations.

### 4. Apple Shortcuts endpoint

- Reuse: `POST /api/v1/transactions`, API keys, `external_id`.
- Build: a thin fork endpoint (e.g. `POST /api/v1/quick_entries`) taking amount, currency,
  merchant/description, date, card, optional exact PLN amount; account defaults to «Семья»;
  trip mode and rules apply on the server.
- Cloudflare Access: service token headers `CF-Access-Client-Id` / `CF-Access-Client-Secret`.
- Deliverable: step-by-step Shortcut build guide.

### 9. Import from Money Lover

- Reuse: CSV import flow and mappings; `RuleImport`.
- Build: a Money Lover preset (columns, date/number format, signs, wallets → accounts, events →
  trips/tags) and a «merchant → category» rule generator from history (needs the export file).

### 5. Subscriptions (MVP)

- Reuse: Bills / `RecurringTransaction` (`bill_type: subscription`), matching, ICS feed, web push.
- Build: Russian subscriptions screen (list, PLN monthly/yearly totals), make sure manual/API
  entries are matched immediately, push reminders N days before renewal for selected items.
- Needs the preview flag or un-gating Bills for our users.

### 7. Trip mode

- Build: `Trip` model (name, dates, default currency, active flag); while active, new entries
  get the trip and its currency by default; «assign all entries in these dates» button;
  trip report (PLN and trip currency, by category).

### 6. Investments

- Reuse: IKE / brokerage / crypto accounts, trades with fees, FIFO lots, realized gains,
  net worth series, investment flows.
- Configure: providers Yahoo (US, Xetra `.DE`, test GPW `.WA`) + Binance public (crypto);
  set accounts to FIFO.
- Build as needed: GPW mapping or Stooq; daily crypto prices including weekends (CoinGecko or a
  weekend job); per-position PnL in PLN and in the security currency with price vs FX split.
- Approximate prices are fine (owner): no paid providers for GPW unless Yahoo fails completely.
- Not doing: tax-grade realized gains (NBP rate of the previous business day). The owner computes
  taxes in another app.

### 8. Reports

- Reuse: Reports page sections and dashboard.
- Build: month vs previous month vs average; subscriptions and trips summaries; capital chart
  (cash + investment accounts) checked against expectations; Russian date formats in charts.

### Later (not MVP)

- Debts and loans.
- «Who» on a transaction.
- Far back burner: PIT-38 helper / tax-grade FX for realized gains (taxes are done elsewhere).

## Core changes

Upstream files changed by the fork, kept short on purpose. Update with every feature.

| File | Why |
| --- | --- |
| — | none yet |

## Open questions

1. **Backups:** the local `sure-backup` folder is only a consistent dump and a short-term undo
   (bad update, accidental deletion); the real copy must leave the NAS. Off-site target to choose:
   Hyper Backup (if already used on the NAS) or rclone (encrypted) to Cloudflare R2 / B2.
2. **Repository:** public GitHub fork of we-promise/sure (owner open to it, 2026-12-20) vs a new
   private repo. A public fork must never contain personal data (exports, `.env`, real names).
3. **Paid with**: storage and UI shape, decided at feature 1.
4. **Preview flag:** Bills and some reports are preview-gated per user; turn the flag on for both
   users or un-gate in the fork.

## Not doing

Budgets and savings goals, bank sync, Money Lover-style wallets, native iOS app.
Debts and loans not now, but the model must allow them later.

## To verify on the running instance

- Reports and the per-transaction exchange rate.
- Recurring matching for manual and API entries.
- Yahoo prices for `.WA` tickers.
- Mobile UX on the owner's iPhone (PWA, Access login, drawer editing).
