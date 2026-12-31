require "test_helper"

class BillsControllerTest < ActionDispatch::IntegrationTest
  teardown do
    travel_back
  end

  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
    @family = @user.family
    @family.recurring_transactions.destroy_all
    ensure_tailwind_build
  end

  test "redirects users without preview access" do
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => false))

    get bills_url

    assert_redirected_to root_path
    assert_match(/preview/i, flash[:alert])
  end

  # container-inset is the page's own colour in light mode, so a list framed
  # with it straight on the page lost its frame: headings floated, and its card
  # sat 4px inside every other card's edge. Inside a card it does show.
  test "no bills view frames a list in the page's own colour" do
    @family.accounts.where(accountable_type: "Depository").update_all(balance: 5_000)
    create_bill(name: "Rent", amount: 1200)
    sub = create_bill(name: "STREAMFLIX", amount: 24.99, bill_type: "subscription")
    sub.recurring_price_changes.create!(effective_on: 2.months.ago.to_date, previous_amount: 19.99,
                                        new_amount: 24.99, currency: "USD", source: "detected")
    declare_income(name: "Frito Lay", amount: -1200, payday: Date.current + 5)
    declare_bill(name: "Curbside Cuts", amount: 150, due: Date.current + 2)

    [ bills_url, bills_url(view: "paycheck"), bills_url(view: "all") ].each do |url|
      get url

      assert_response :success
      on_page = Nokogiri::HTML(response.body).xpath(
        "//main//*[contains(concat(' ', @class, ' '), ' bg-container-inset ')]" \
        "[not(ancestor::*[contains(concat(' ', @class, ' '), ' bg-container ')])]"
      )
      assert_empty on_page.map { |node| node["class"] }, "#{url} frames something in container-inset on the page"
    end
  end

  test "index lists a bill" do
    bill = create_bill(name: "Rent", amount: 1200)

    get bills_url

    assert_response :success
    assert_match "Rent", response.body
  end

  # Every regular payment is listed, a transfer between own accounts too. Income is not one, and
  # a paused row was explicitly set aside, so it is folded below the list.
  test "index leaves out income, folds paused rows and shows every transfer" do
    create_bill(name: "Real bill", amount: 50)
    create_bill(name: "Salary deposit", amount: -2000)
    create_bill(name: "Paused bill", amount: 30, status: "inactive")
    # A recurring transfer into a credit card is a real obligation with a
    # real due date -- it belongs on the pay-run page, marked as what it is.
    create_bill(name: "Card payment", amount: 100,
                destination_account_id: accounts(:credit_card).id)
    create_bill(name: "Moved to savings", amount: 100,
                destination_account_id: accounts(:investment).id)

    get bills_url

    assert_response :success
    assert_match "Real bill", response.body
    assert_match "Card payment", response.body
    assert_no_match "Salary deposit", response.body
    assert_match "Moved to savings", response.body
    assert_select "details:not([open]) [data-testid=payment-row]", text: /Paused bill/, count: 1
  end

  test "index says how late an overdue bill is" do
    overdue_day = 10.days.ago.to_date
    create_bill(name: "Late bill", amount: 75,
                expected_day_of_month: overdue_day.day,
                last_occurrence_date: 2.months.ago.to_date,
                next_expected_date: overdue_day)

    get bills_url

    assert_response :success
    assert_match "Late bill", response.body

    assert_match I18n.t("bills.row.late", count: 10, date: I18n.l(overdue_day, format: :day_month)), response.body
  end

  test "a paused bill's drawer and payment drawer say Paused, not overdue" do
    late = 6.days.ago.to_date
    bill = create_bill(name: "Paused gym", amount: 40, expected_day_of_month: late.day,
                       last_occurrence_date: 2.months.ago.to_date, next_expected_date: late)
    bill.mark_inactive!
    occurrence = bill.recurring_occurrences.open_status.sole
    assert_equal :overdue, occurrence.derived_state, "premise: the leftover is past its grace"

    paused = I18n.t("recurring_transactions.status.inactive")

    [ -> { get_bill_drawer(bill) }, -> { get recurring_occurrence_url(occurrence) } ].each do |visit|
      visit.call

      assert_response :success
      assert_select "p.text-secondary", text: /#{paused} · /
      assert_select ".text-destructive", text: /#{paused}/, count: 0
      assert_no_match(/Overdue by/, response.body)
    end

    # The payment drawer's ring takes the same tone.
    get recurring_occurrence_url(occurrence)
    assert_no_match "var(--color-destructive)", response.body
  end

  # The overview files a bill snoozed past payday under that payday's marker.
  # The income plan kept it before payday, at its old date, and called the
  # $100 in the bank short.
  test "the income plan files a bill snoozed past payday under that payday" do
    @family.accounts.where(accountable_type: "Depository").update_all(balance: 0)
    accounts(:depository).update_column(:balance, 100)
    declare_income(name: "Frito Lay", amount: -1200, payday: Date.current + 3)
    power = declare_bill(name: "Power Co", amount: 120, due: Date.current - 6)
    occurrence = power.recurring_occurrences.open_status.order(:due_on).first
    occurrence.snooze!(Date.current + 7)

    get bills_url(view: "paycheck")

    assert_response :success
    assert_no_match I18n.t("bills.paycheck.shortfall_label"), response.body
    row = assert_select("a[href=?]", bill_path(power, occurrence: occurrence.id)).first.ancestors("div").first
    assert_equal I18n.l(Date.current + 7, format: :short), row.at_css("span").text.strip
  end

  test "an estimated bill says it is approximate in its row and its window" do
    bill = create_bill(name: "Power Co", amount: 96.40, amount_strategy: "average", expected_amount_avg: 96.40,
                       expected_amount_min: 71.12, expected_amount_max: 131.80)

    get bills_url
    assert_response :success
    assert_match "~$96.40", response.body

    get_bill_drawer(bill)
    assert_response :success
    assert_select "dialog p", text: "~$96.40"
  end

  test "index cannot see another family's bills" do
    families(:empty).recurring_transactions.create!(
      name: "Someone else's rent",
      amount: 999,
      currency: "USD",
      expected_day_of_month: 1,
      last_occurrence_date: Date.current,
      next_expected_date: 1.month.from_now.to_date,
      status: "active"
    )

    get bills_url

    assert_response :success
    assert_no_match "Someone else's rent", response.body
  end

  test "index redirects when the family has turned recurring transactions off" do
    @family.update!(recurring_transactions_disabled: true)

    get bills_url

    assert_redirected_to root_path
  end

  # The headline answers "how much do I owe", which is one number, so foreign-currency
  # bills are converted rather than suppressing the total the way this first did.
  test "index totals bills in the family currency" do
    create_bill(name: "Domestic bill", amount: 100)
    create_bill(name: "Foreign bill", amount: 50, currency: "EUR")
    ExchangeRate.create!(from_currency: "EUR", to_currency: @family.currency, date: Date.current, rate: 2)

    get bills_url

    assert_response :success
    assert_match "200", response.body
  end

  test "index still totals what it can when a rate is missing" do
    create_bill(name: "Domestic bill", amount: 100)
    create_bill(name: "Unconvertible bill", amount: 50, currency: "JPY")

    get bills_url

    assert_response :success
    assert_match "Unconvertible bill", response.body
    assert_match I18n.t("bills.index.unconvertible", count: 1), response.body
  end

  # Three concurrent subscriptions to one merchant, at different prices on
  # different days, are three real bills and render as three rows.
  test "index shows separate subscription tiers as separate rows" do
    create_bill(name: "TWITCH", amount: 5.99, expected_day_of_month: 8)
    create_bill(name: "TWITCH", amount: 11.99, expected_day_of_month: 2)
    create_bill(name: "TWITCH", amount: 24.99, expected_day_of_month: 21)

    get bills_url

    assert_response :success
    assert_operator response.body.scan("TWITCH").size, :>=, 3
  end

  # The row's detail once described the SERIES definition while the bill's
  # detail described the current occurrence, so an overdue bill greeted you
  # with "Next payment" in one surface and "Overdue" in the other.
  test "the row and the drawer tell the same story about an overdue bill" do
    overdue_day = 6.days.ago.to_date
    bill = create_bill(name: "Late Co", amount: 5.99,
                       expected_day_of_month: overdue_day.day,
                       last_occurrence_date: 2.months.ago.to_date,
                       next_expected_date: overdue_day)
    occurrence = bill.recurring_occurrences.order(:due_on).detect(&:overdue?)
    assert occurrence, "the fixture must actually be overdue"

    phrase = I18n.t("bills.row.late", count: (Date.current - occurrence.effective_due_on).to_i,
                    date: I18n.l(occurrence.effective_due_on, format: :day_month))

    get bills_url
    assert_match phrase, response.body

    get_bill_drawer(bill)
    assert_match phrase, response.body
  end

  # There is no bill page: everything about a bill is in its drawer, and its
  # actions sit in the drawer's header.
  test "the drawer is the whole bill, actions included" do
    bill = create_bill(name: "Power Co", amount: 80)

    get_bill_drawer(bill)

    assert_response :success
    assert_select "dialog header", text: /Power Co/
    assert_select "dialog header form[action=?]", toggle_status_recurring_transaction_path(bill)
    assert_select "dialog header form[action=?] [data-turbo-frame=_top]", recurring_transaction_path(bill)
    assert_select "dialog header a[href=?]", edit_recurring_transaction_path(bill)
    assert_select "a[href=?]", bill_path(bill), count: 0
  end

  test "the paycheck view prompts for income, then plans around it" do
    create_bill(name: "Rent", amount: 2150)

    get bills_url(view: "paycheck")
    assert_response :success
    assert_match I18n.t("bills.paycheck.empty.title"), response.body

    payday = Date.current + 3
    @family.recurring_transactions.create!(
      name: "Paycheck", account: accounts(:depository), amount: -1840, currency: "USD",
      bill_type: "income", expected_day_of_month: payday.day, anchor_date: payday,
      last_occurrence_date: payday, next_expected_date: payday, status: "active", manual: true
    )

    get bills_url(view: "paycheck")
    assert_response :success
    assert_match I18n.l(payday, format: :short), response.body
    assert_match I18n.t("bills.paycheck.period_source", source: "Paycheck"), response.body
    assert_match "Rent", response.body
    assert_match I18n.t("bills.paycheck.safe_after_bills"), response.body
  end

  # A lone materialized paycheck landing today collapses the planner's
  # boundary list to a single date, which yields an empty plan; the page must
  # treat that like no plan instead of crashing on plan.last.
  test "the paycheck view survives a lone paycheck landing today" do
    series = @family.recurring_transactions.create!(
      name: "Paycheck", account: accounts(:depository), amount: -1840, currency: "USD",
      bill_type: "income", expected_day_of_month: Date.current.day, anchor_date: Date.current,
      last_occurrence_date: Date.current, next_expected_date: Date.current,
      status: "active", manual: true
    )
    series.recurring_occurrences.where("due_on > ?", Date.current).delete_all

    get bills_url(view: "paycheck")

    assert_response :success
    assert_match I18n.t("bills.paycheck.empty.title"), response.body
  end

  # With no plan there is no paycheck and no period, so the chips would open a
  # chat that can only say so. The review button proves AI is available, so
  # the missing chips can't pass for want of AI.
  test "the paycheck view offers its AI chips only with a plan" do
    Provider::Registry.stubs(:preferred_llm_provider).returns(Object.new)
    use_ai_routes
    chips = %w[due_before_paycheck safe_to_spend].map { |key| ERB::Util.html_escape(I18n.t("bills.ai_prompts.#{key}")) }

    get bills_url(view: "paycheck")

    assert_response :success
    assert_match I18n.t("bills.paycheck.empty.title"), response.body
    chips.each { |chip| refute_includes response.body, chip }

    # Paused income is listed but defines no paydays: still no plan, no chips.
    income = declare_income(name: "Paycheck", amount: -1840, payday: Date.current + 3)
    income.update!(status: "paused")

    get bills_url(view: "paycheck")

    assert_response :success
    assert_match "Paycheck", response.body
    assert_match I18n.t("bills.paycheck.empty.title"), response.body
    chips.each { |chip| refute_includes response.body, chip }

    income.update!(status: "active")

    get bills_url(view: "paycheck")

    assert_response :success
    assert_no_match I18n.t("bills.paycheck.empty.title"), response.body
    chips.each { |chip| assert_includes response.body, chip }
  end

  # The id is resolved through the series, so one from another bill cannot be
  # borrowed to render someone else's cycle.
  test "an occurrence id from another bill is ignored" do
    mine = create_bill(name: "Streaming Plus", amount: 15.99)
    other = create_bill(name: "Gym", amount: 40)
    stranger = other.recurring_occurrences.order(:due_on).first

    get_bill_drawer(mine, occurrence: stranger.id)

    assert_response :success
    assert_select "dialog p", text: "$15.99"
    assert_no_match(/\$40\.00/, response.body)
  end

  # The page's whole job. A single "Bills $695.60" against $357.48 of visible
  # rows is a number nothing on screen can account for, so due and reserved
  # are stated apart and their sum is never shown at all.
  test "the paycheck view states due and reserved separately and never their sum" do
    payday = Date.current + 3
    declare_income(name: "Frito Lay", amount: -1200, payday: payday)
    declare_bill(name: "Streaming", amount: 20, due: Date.current + 5)
    # Bigger than one paycheck and due in the next one, so its overflow is
    # genuinely reserved out of the first.
    declare_bill(name: "Insurance", amount: 1500, due: payday + 31)

    get bills_url(view: "paycheck")

    assert_response :success
    assert_match I18n.t("bills.paycheck.due_this_period"), response.body
    assert_match I18n.t("bills.paycheck.reserved_ahead"), response.body
    assert_match I18n.t("bills.paycheck.safe_after_bills"), response.body

    paycheck = RecurringTransaction::PaycheckPlanner.new(@family, user: @user).plan
                 .find { |period| period.income.positive? }
    assert paycheck.due_total.positive?
    assert paycheck.reserved_total.positive?
    assert_match money_string(paycheck.due_total), response.body
    assert_match money_string(paycheck.reserved_total), response.body

    # Asserting the combined figure is simply ABSENT does not work: period
    # totals can collide across periods by arithmetic, so the test would pass
    # or fail on a coincidence. What is actually being
    # pinned is that no label survives for a combined bills figure to render
    # under -- which fails the moment one is reintroduced.
    assert_nil I18n.t("bills.paycheck.bills_that_period", default: nil)
    assert_nil I18n.t("bills.paycheck.obligations_line", default: nil)
  end

  # The breakdown is the allocation bar's legend: in a period that isn't short,
  # each figure carries a swatch in its segment's colour, so the bar reads
  # without a second key.
  test "the paycheck breakdown keys each figure to its allocation bar segment" do
    payday = Date.current + 3
    declare_income(name: "Frito Lay", amount: -1200, payday: payday)
    declare_bill(name: "Streaming", amount: 20, due: Date.current + 5)
    declare_bill(name: "Insurance", amount: 1500, due: payday + 31)

    get bills_url(view: "paycheck")

    assert_response :success
    bars = css_select("section div.flex[role=img]")
    assert_equal 2, bars.size

    bars.each do |bar|
      segment_colours = bar.css("div").map { |segment| segment["class"] }
      swatch_colours = bar.ancestors("section").first.css("[data-paycheck-legend-swatch]").map { |swatch| swatch["class"][/bg-\S+/] }
      assert_equal segment_colours, swatch_colours
    end
    assert_equal %w[bg-inverse bg-subdued bg-success], bars.first.css("div").map { |segment| segment["class"] }
  end

  # A short period's bar splits into what the paycheck covers and what it is
  # short. Only the shortfall is a figure in the breakdown, so only it gets a
  # swatch; the covered part stays unlabelled.
  test "a short paycheck keys only its shortfall to the allocation bar" do
    payday = Date.current + 3
    declare_income(name: "Frito Lay", amount: -1200, payday: payday)
    declare_bill(name: "Rent", amount: 2000, due: payday + 1)

    get bills_url(view: "paycheck")

    assert_response :success
    bar = css_select("section div.flex[role=img]").first
    assert_equal %w[bg-subdued bg-destructive], bar.css("div").map { |segment| segment["class"] }
    swatches = bar.ancestors("section").first.css("[data-paycheck-legend-swatch]")
    assert_equal %w[bg-destructive], swatches.map { |swatch| swatch["class"][/bg-\S+/] }
  end

  # The window before the first payday has no income to allocate, so it is
  # reported above the timeline as a warning rather than drawn as a pay period
  # with an empty paycheck. The shortfall names the obligation, not the slice
  # the planner parked in this window, and never asks the user to operate on
  # the allocation itself.
  test "the gap before the first payday is a banner, not a period in the timeline" do
    # The banner reports a shortfall, and a shortfall now means the cash cannot
    # reach, not merely that the window earns nothing. Pin the balance under the
    # bill so the condition this test is about actually holds.
    @family.accounts.where(accountable_type: "Depository").update_all(balance: 100)
    declare_income(name: "Frito Lay", amount: -1200, payday: Date.current + 4)
    declare_bill(name: "Watson Property", amount: 2150, due: Date.current + 3)

    get bills_url(view: "paycheck")

    assert_response :success
    plan = RecurringTransaction::PaycheckPlanner.new(@family, user: @user).plan
    bridge = plan.find(&:bridge?)

    assert_match I18n.t("bills.paycheck.shortfall_label"), response.body
    assert_match I18n.t("bills.paycheck.shortfall_amount", amount: money_string(bridge.shortfall)), response.body
    assert_match I18n.t("bills.paycheck.shortfall_largest"), response.body
    assert_match "Watson Property", response.body
    assert_match I18n.t("bills.paycheck.review_plan"), response.body

    # The banner is the whole report on that window, so the timeline holds one
    # entry per real paycheck and no empty-paycheck row.
    assert plan.count { |period| !period.bridge? }.positive?
    assert_no_match I18n.t("bills.paycheck.before_next_paycheck", date: I18n.l(bridge.ends_on + 1, format: :short)),
      response.body, "the leading window is reported by the banner, not drawn as a pay period"

    assert_no_match(/set-aside|set aside/i, response.body,
      "nothing on this page asks the user to perform the planner's own bookkeeping")
  end

  # The strip read the stored next_expected_date column while the plan read
  # occurrences, so one series could name two different next paydays on one
  # screen.
  test "the income strip names the same payday the plan does" do
    payday = Date.current + 6
    income = declare_income(name: "Frito Lay", amount: -1200, payday: payday)
    income.update_columns(next_expected_date: Date.current - 1)

    get bills_url(view: "paycheck")

    assert_response :success
    assert_match I18n.t("bills.paycheck.income_next_payday", date: I18n.l(payday, format: :short)), response.body
    assert_no_match(/#{Regexp.escape(I18n.l(Date.current - 1, format: :short))}/, response.body,
      "the stale column date must not appear anywhere on the page")
  end

  # The schedule was a bare disclosure: its eyebrow, headline and Manage sat on
  # the page background. It is a card now, like the pulse on the overview.
  test "the income schedule sits on a card" do
    declare_income(name: "Frito Lay", amount: -1200, payday: Date.current + 6)

    get bills_url(view: "paycheck")

    assert_response :success
    assert_select "details.bg-container.rounded-xl.shadow-border-xs > summary",
                  text: /#{Regexp.escape(I18n.t("bills.paycheck.income_section_title"))}/
  end

  # An auto-detected inflow sat in the list looking exactly like a real payday
  # source while moving no number on the page.
  test "income the planner cannot use says so" do
    declare_income(name: "Frito Lay", amount: -1200, payday: Date.current + 3)
    detected = declare_income(name: "To Car Vault", amount: -0.01, payday: Date.current + 2)
    detected.update!(manual: false)
    # Something to cover, or the page is the all-clear state and no period
    # renders a heading at all.
    declare_bill(name: "Streaming", amount: 20, due: Date.current + 5)

    get bills_url(view: "paycheck")

    assert_response :success
    assert_match I18n.t("bills.paycheck.income_detected"), response.body
    assert_match I18n.l(Date.current + 3, format: :short), response.body
    assert_match I18n.t("bills.paycheck.period_source", source: "Frito Lay"), response.body,
      "the declared source heads the period, so the detected one two days earlier cannot have sliced it"
  end

  # Four cards each saying "nothing due" is not a better way to say that
  # everything is covered.
  test "an income schedule with nothing to cover renders one state, not empty cards" do
    declare_income(name: "Frito Lay", amount: -1200, payday: Date.current + 3)

    get bills_url(view: "paycheck")

    assert_response :success
    assert_match I18n.t("bills.paycheck.all_clear.title"), response.body
    assert_no_match I18n.t("bills.paycheck.reserved_ahead"), response.body
  end

  # A bill opens over the list, the way a transaction or a budget category
  # does, rather than expanding inline under its row.
  test "a bill opens in the drawer and tells its story there" do
    bill = create_bill(name: "Rent", amount: 2150)
    occurrence = bill.recurring_occurrences.order(:due_on).first
    entry = accounts(:depository).entries.create!(
      date: Date.current, amount: 2150, currency: "USD", name: "WATSON PROPERTY",
      entryable: Transaction.new
    )
    RecurringTransaction::Allocator.new(occurrence).allocate!(amount: "2150", entry: entry)

    get_bill_drawer(bill)

    assert_response :success
    assert_select "turbo-frame#drawer dialog h2", text: "Rent"
    assert_no_match(/<html/, response.body, "the drawer renders frame-only, no layout")

    assert_select "[data-testid=payment-history] a[data-turbo-frame=drawer][href=?]", entry_path(entry), text: /\$2,150\.00/
  end

  # A form inside a frame answers into that frame. Pause and Delete redirect to
  # a whole page, so inside the drawer they would only empty it and leave the
  # list behind them stale.
  test "the drawer's pause and delete submit to the whole page" do
    bill = create_bill(name: "Rent", amount: 2150)

    get_bill_drawer(bill)

    assert_response :success
    [ toggle_status_recurring_transaction_path(bill), recurring_transaction_path(bill) ].each do |action|
      assert_select "form[action=?] button[data-turbo-frame=_top]", action
    end
  end

  # The row is a real link, so a cmd-click, a pasted URL or a notification
  # arrives with no frame to render into. A bare dialog with no page around it
  # never opens, so the overview renders and its drawer frame loads the bill.
  test "a bill visited directly opens over the list" do
    bill = create_bill(name: "Power Co", amount: 80)
    occurrence = bill.recurring_occurrences.order(:due_on).first

    get bill_url(bill, display: "drawer", occurrence: occurrence.id)

    assert_response :success
    assert_select "turbo-frame#drawer[src=?]", bill_path(bill, display: "drawer", occurrence: occurrence.id)
    assert_select "dialog#drawer, turbo-frame#drawer dialog", count: 0
    assert_match I18n.t("bills.index.title"), response.body
  end

  test "a bill visited directly opens over whichever bills view it names" do
    bill = create_bill(name: "Power Co", amount: 80)
    occurrence = bill.recurring_occurrences.order(:due_on).first

    %w[all calendar paycheck].each do |view|
      get bill_url(bill, view: view, occurrence: occurrence.id)

      assert_response :success
      assert_select "turbo-frame#drawer[src=?]", bill_path(bill, display: "drawer", occurrence: occurrence.id)
    end
  end

  # Pause from any drawer opened since redirects back to the visited URL. That
  # refresh is for the list; opening the visited bill again would swap the
  # drawer someone was using for one they had already closed.
  test "a redirect back to a visited bill's URL does not reopen it" do
    bill = create_bill(name: "Power Co", amount: 80)

    get bill_url(bill), headers: { "HTTP_REFERER" => bill_url(bill) }

    assert_response :success
    assert_select "turbo-frame#drawer[src]", count: 0
  end

  test "a bill from another family is not found, even directly" do
    other = families(:empty).recurring_transactions.create!(
      name: "Elsewhere", amount: 10, currency: "USD", expected_day_of_month: 1,
      last_occurrence_date: 1.month.ago.to_date, next_expected_date: Date.current, status: "active"
    )

    get bill_url(other)
    assert_response :not_found
  end

  test "the paycheck view lists declared income with an edit affordance" do
    payday = Date.current + 3
    income = @family.recurring_transactions.create!(
      name: "Paycheck", account: accounts(:depository), amount: -1840, currency: "USD",
      bill_type: "income", expected_day_of_month: payday.day, anchor_date: payday,
      last_occurrence_date: payday, next_expected_date: payday, status: "active", manual: true
    )

    get bills_url(view: "paycheck")

    assert_response :success
    assert_match I18n.t("bills.paycheck.income_section_title"), response.body
    assert_match edit_recurring_transaction_path(income), response.body
    assert_match bill_path(income), response.body, "income opens the same drawer as bills for pause and delete"
  end

  test "trial and renewal follow the bill into its detail" do
    sub = create_bill(name: "STREAMFLIX", amount: 24.99)
    sub.update!(bill_type: "subscription", trial_ends_on: Date.current + 5,
                renews_on: Date.current + 30)

    # They change what you might do about the bill today.
    get_bill_drawer(sub)
    assert_response :success
    assert_match I18n.t("bills.detail.trial_chip", date: I18n.l(Date.current + 5, format: :short)),
      response.body, "the drawer lost the trial chip"
    assert_match I18n.t("bills.detail.renews_chip", date: I18n.l(Date.current + 30, format: :short)),
      response.body, "the drawer lost the renewal date"
  end

  test "the ical feed serves upcoming occurrences with a member token and rejects garbage" do
    create_bill(name: "Rent", amount: 2150)

    get bills_feed_url(token: @family.bills_feed_token_for(@user))
    assert_response :success
    assert_match "BEGIN:VCALENDAR", response.body
    assert_match "Rent", response.body

    get bills_feed_url(token: "tampered")
    assert_response :not_found
  end

  test "reset_feed_token rotates the family token and returns to the bills" do
    old_token = @family.bills_feed_token!

    post reset_feed_token_bills_url

    assert_redirected_to bills_path
    assert_equal I18n.t("bills.reset_feed_token.done"), flash[:notice]
    assert_not_equal old_token, @family.reload.bills_feed_token
  end

  test "reset_feed_token refuses GET" do
    # GET /bills/reset_feed_token falls through to bills#show (id:
    # "reset_feed_token"), which 404s on lookup; the point is that it can
    # never reach the reset action.
    route = Rails.application.routes.recognize_path("/bills/reset_feed_token", method: :get)
    assert_equal "show", route[:action], "GET must never reach the reset action"

    get "/bills/reset_feed_token"
    assert_response :not_found
  end

  # A cancellation date does not stop the schedule, so the same bill can read
  # "Cancelled" on one surface and "Overdue" on another. The detail surfaces
  # have to admit that rather than let the two claims sit apart.
  test "a cancelled but still-scheduled bill says so, with the action that stops it" do
    bill = create_bill(name: "Streamly", amount: 15, bill_type: "subscription",
                       cancelled_on: 3.days.ago.to_date)
    assert bill.cancelled_on.present? && bill.active?, "premise: cancelled yet still running"

    get_bill_drawer(bill)
    assert_response :success
    assert_includes response.body,
      I18n.t("bills.cancelled_still_scheduled", date: I18n.l(bill.cancelled_on, format: :short))
    assert_includes response.body, toggle_status_recurring_transaction_path(bill)
  end

  test "a paused bill does not repeat the cancellation notice" do
    bill = create_bill(name: "Streamly", amount: 15, bill_type: "subscription",
                       cancelled_on: 3.days.ago.to_date, status: "paused")
    get_bill_drawer(bill)
    assert_response :success
    refute_includes response.body,
      I18n.t("bills.cancelled_still_scheduled", date: I18n.l(bill.cancelled_on, format: :short))
  end

  # Pause, inactive and paused were three words for one thing, and the filter
  # asked for the one the button never writes.
  test "a bill you paused is findable under Paused" do
    bill = create_bill(name: "Gym", amount: 40)
    post toggle_status_recurring_transaction_path(bill)
    assert_equal "inactive", bill.reload.status,
      "premise: the Pause button stores inactive, not paused"

    get bills_url(view: "all", q: { status: "paused" })
    assert_includes response.body, "Gym",
      "the filter has to ask for what the button actually writes"
  end

  test "the word for a paused bill is the same everywhere the user sees it" do
    bill = create_bill(name: "Gym", amount: 40)
    post toggle_status_recurring_transaction_path(bill)

    # The badge, the filter option and the confirmation all have to agree.
    # "Pause" stays the verb on the button; "Paused" is the state.
    state = I18n.t("recurring_transactions.status.#{bill.reload.status}")
    assert_equal "Paused", state
    assert_equal state, I18n.t("bills.all.status_filters.paused")
    assert_match(/#{state}/, I18n.t("recurring_transactions.marked_inactive"))
  end

  # toggle_status is shared with Settings > Recurring, which manages income and
  # transfers too, so its confirmation must not talk about bills.
  test "the pause confirmation does not assume the record is a bill" do
    [ "recurring_transactions.marked_inactive", "recurring_transactions.marked_active" ].each do |key|
      refute_match(/bills?/i, I18n.t(key),
        "#{key} is shown on the shared Recurring surface as well as Bills")
    end
  end

  test "the status filter does not offer words for states nobody can reach" do
    # `ended` only ever comes from dismissing a suggestion, so it is labelled
    # for what produced it rather than as a bill lifecycle.
    assert_equal "Dismissed", I18n.t("bills.all.status_filters.ended")
    assert_equal "Dismissed", I18n.t("recurring_transactions.status.ended")
  end

  # --- Onboarding: detection from the Bills page ---

  test "empty page with transaction history offers detection beside Add bill" do
    create_transaction_entry(name: "Coffee", amount: 20, date: Date.current)

    get bills_url

    assert_response :success
    assert_select "a[href=?][data-turbo-method=post]", detect_bills_path
    assert_match I18n.t("bills.index.empty.action"), response.body
  end

  test "empty page with no transactions hides detection and explains why" do
    Entry.where(account: @family.accounts).delete_all

    get bills_url

    assert_response :success
    assert_select "a[href=?]", detect_bills_path, count: 0
    assert_match I18n.t("bills.index.empty.no_history_description"), response.body
  end

  test "detect creates suggestions, counts only them, and the strip offers review" do
    3.times do |i|
      create_transaction_entry(name: "GYM MEMBERSHIP", amount: 40, date: Date.current - i.months)
    end

    post detect_bills_url

    assert_redirected_to bills_path
    assert_equal I18n.t("bills.detect.found", count: 1), flash[:notice]

    follow_redirect!
    assert_match "GYM MEMBERSHIP", response.body
    assert_match I18n.t("recurring_transactions.suggested.confirm"), response.body
  end

  test "detect does not resurrect a dismissed pattern" do
    # Same identity as the entries below (name, currency, account, blank
    # dedup scope): the ended tombstone claims the pattern and blocks it.
    create_bill(name: "GYM MEMBERSHIP", amount: 40, status: "ended", dedup_scope: "", manual: false)
    3.times do |i|
      create_transaction_entry(name: "GYM MEMBERSHIP", amount: 40, date: Date.current - i.months)
    end

    post detect_bills_url

    assert_equal I18n.t("bills.detect.none_found"), flash[:notice]
    assert_equal 0, @family.recurring_transactions.suggested.count
  end

  test "detect refuses GET" do
    # GET /bills/detect falls through to bills#show (id: "detect"), which
    # 404s on lookup; the point is that it can never reach the detect action.
    route = Rails.application.routes.recognize_path("/bills/detect", method: :get)
    assert_equal "show", route[:action], "GET must never reach the detect action"

    get "/bills/detect"
    assert_response :not_found
  end

  test "detect on an upgraded instance reconstructs paid history" do
    last_month_ninth = Date.current.beginning_of_month + 8.days - 1.month
    bill = create_bill(name: "CITY WATER", amount: 80, dedup_scope: "",
                       expected_day_of_month: 9,
                       last_occurrence_date: last_month_ninth,
                       next_expected_date: last_month_ninth + 1.month)
    create_transaction_entry(name: "CITY WATER", amount: 80, date: last_month_ninth)
    RecurringOccurrence.where(recurring_transaction: bill).delete_all

    post detect_bills_url

    assert bill.recurring_occurrences.paid.where(due_on: last_month_ninth).exists?,
      "the first-run backfill closes history a real entry anchors"
  end

  test "index materializes occurrences for an upgraded instance" do
    bill = create_bill(name: "Rent", amount: 1200)
    RecurringOccurrence.where(recurring_transaction: bill).delete_all

    get bills_url

    assert_response :success
    assert_operator bill.recurring_occurrences.count, :>, 0
    assert_match "Rent", response.body
  end

  test "index creates no occurrences when the family has no active series" do
    get bills_url

    assert_response :success
    assert_equal 0, @family.recurring_occurrences.count
  end

  test "an overdue-only family sees its overdue bill, not the empty state" do
    overdue_day = 10.days.ago.to_date
    bill = create_bill(name: "Late bill", amount: 75,
                       expected_day_of_month: overdue_day.day,
                       last_occurrence_date: 2.months.ago.to_date,
                       next_expected_date: overdue_day)
    # Strip the future so only the overdue occurrence remains: the empty-state
    # condition used to ignore @overdue and rendered both at once.
    bill.recurring_occurrences.where("due_on > ?", Date.current).delete_all

    get bills_url

    assert_response :success
    assert_match "Late bill", response.body
    assert_no_match I18n.t("bills.index.empty.title"), response.body
  end

  test "the bill drawer offers smart configure only when AI is available" do
    bill = create_bill(name: "Power Co", amount: 80)

    Provider::Registry.stubs(:preferred_llm_provider).returns(Object.new)

    use_ai_routes
    get_bill_drawer(bill)
    assert_response :success
    assert_match smart_configuration_bill_path(bill), response.body

    Provider::Registry.stubs(:preferred_llm_provider).returns(nil)

    use_no_ai
    get_bill_drawer(bill)
    assert_response :success
    assert_no_match smart_configuration_bill_path(bill), response.body
  end

  test "price changes on accounts the member cannot reach stay off the page" do
    hidden = create_bill(name: "Hidden brokerage sub", amount: 24.99, account: accounts(:investment))
    hidden.update!(bill_type: "subscription")
    hidden.recurring_price_changes.create!(
      effective_on: Date.current - 5, previous_amount: 19.99, new_amount: 24.99,
      currency: "USD", source: "detected"
    )
    visible = create_bill(name: "Visible sub", amount: 9.99)
    visible.update!(bill_type: "subscription")
    visible.recurring_price_changes.create!(
      effective_on: Date.current - 5, previous_amount: 7.99, new_amount: 9.99,
      currency: "USD", source: "detected"
    )

    member = users(:family_member)
    member.update!(preferences: (member.preferences || {}).merge("preview_features_enabled" => true))
    sign_in member

    get bills_url
    assert_response :success
    assert_match "Visible sub", response.body
    assert_no_match "Hidden brokerage sub", response.body

    get bills_url(view: "all")
    assert_response :success
    assert_match "Visible sub", response.body
    assert_no_match "Hidden brokerage sub", response.body
  end

  test "the suggested strip only shows series on accounts the member can reach" do
    create_suggested(name: "Hidden brokerage sub", account: accounts(:investment))
    create_suggested(name: "Visible sub", account: accounts(:depository))

    member = users(:family_member)
    member.update!(preferences: (member.preferences || {}).merge("preview_features_enabled" => true))
    sign_in member
    get bills_url

    assert_response :success
    assert_match "Visible sub", response.body
    assert_no_match "Hidden brokerage sub", response.body
  end

  test "income suggestions stay out of the bills review strip" do
    create_suggested(name: "Gym sub", account: accounts(:depository))
    create_suggested(name: "ACME PAYROLL", account: accounts(:depository), amount: -2500, bill_type: "income")

    get bills_url

    assert_response :success
    assert_match "Gym sub", response.body
    assert_no_match "ACME PAYROLL", response.body
  end

  test "detect counts only bills, not income it found" do
    3.times do |i|
      create_transaction_entry(name: "GYM MEMBERSHIP", amount: 40, date: Date.current - i.months)
      create_transaction_entry(name: "ACME PAYROLL", amount: -2500, date: Date.current - i.months)
    end

    post detect_bills_url

    assert @family.recurring_transactions.suggested.exists?(name: "ACME PAYROLL", bill_type: "income")
    assert_equal I18n.t("bills.detect.found", count: 1), flash[:notice]
  end

  # Ending a bill leaves its scheduled occurrences behind with any suggestion made before.
  test "an ended bill with a suggestion left behind stays off the page" do
    due = Date.current - 3
    bill = declare_bill(name: "OLD GYM", amount: 40, due: due)
    RecurringTransaction::OccurrenceGenerator.new(bill).generate!
    charge = create_transaction_entry(name: "OLD GYM", amount: 40, date: due)
    RecurringTransaction::Allocator.new(bill.recurring_occurrences.order(:due_on).first).allocate_matched!(
      entry: charge, state: "suggested", confidence: 0.7, signals: { name: 0.35 }
    )
    bill.update!(status: "ended")

    get bills_url

    assert_response :success
    assert_match I18n.t("bills.index.empty.title"), response.body
    assert_select "[data-testid=payment-row]", 1
    assert_select "details:not([open]) [data-testid=payment-row]", text: /OLD GYM/
  end

  # The bridge is filtered out of the timeline, and only a shortfall earned a
  # banner, so a bill due before payday that the cash comfortably covered
  # appeared nowhere on the page built to answer what is due before payday.
  test "a covered bridge window still shows what is due before payday" do
    @family.accounts.where(accountable_type: "Depository").update_all(balance: 5_000)
    declare_income(name: "Frito Lay", amount: -1200, payday: Date.current + 5)
    declare_bill(name: "Curbside Cuts", amount: 150, due: Date.current + 2)

    get bills_url(view: "paycheck")

    assert_response :success
    assert_match I18n.t("bills.paycheck.bridge_label"), response.body
    assert_match "Curbside Cuts", response.body
    assert_no_match(/#{Regexp.escape(I18n.t("bills.paycheck.shortfall_label"))}/, response.body,
      "the cash covers it, so nothing is short")
  end

  test "a covered bridge is never rendered as a timeline row" do
    @family.accounts.where(accountable_type: "Depository").update_all(balance: 5_000)
    declare_income(name: "Frito Lay", amount: -1200, payday: Date.current + 5)
    declare_bill(name: "Curbside Cuts", amount: 150, due: Date.current + 2)

    get bills_url(view: "paycheck")

    assert_response :success
    assert_no_match(/-\$150\.00/, response.body,
      "a timeline row prints income minus obligations, which is a deficit on a window that earns nothing")
  end

  # The strip printed a name and an amount only, so a bill due last week and
  # the same bill next month read as one entry listed twice. Its rows also
  # opened the bill drawer while the same bill in a period card opened the
  # occurrence drawer.
  test "the covered bridge shows each bill's due date and opens its occurrence" do
    @family.accounts.where(accountable_type: "Depository").update_all(balance: 5_000)
    declare_income(name: "Frito Lay", amount: -1200, payday: Date.current + 5)
    due = Date.current + 2
    bill = declare_bill(name: "Curbside Cuts", amount: 150, due: due)
    occurrence = bill.recurring_occurrences.find_by!(due_on: due)

    get bills_url(view: "paycheck")

    assert_response :success
    assert_select "[data-paycheck-bridge] [data-paycheck-item]", 1 do
      assert_select "[data-paycheck-item-date]", text: I18n.l(due, format: :short)
      assert_select "a[href=?][data-turbo-frame=drawer]", bill_path(bill, occurrence: occurrence.id), text: "Curbside Cuts"
    end
  end

  # Keyed on the occurrence's own overdue? (grace included), not on a raw
  # past date: the row inside its grace is what tells the two apart.
  test "only an occurrence past its grace is marked overdue" do
    travel_to Date.current.beginning_of_month + 14.days

    @family.accounts.where(accountable_type: "Depository").update_all(balance: 5_000)
    declare_income(name: "Frito Lay", amount: -1200, payday: Date.current + 5)
    declare_bill(name: "Late Gym", amount: 40, due: Date.current - 5)
    declare_bill(name: "Grace Water", amount: 60, due: Date.current - 1)
    declare_bill(name: "Curbside Cuts", amount: 150, due: Date.current + 2)
    declare_bill(name: "Next Period Phone", amount: 70, due: Date.current + 8)

    get bills_url(view: "paycheck")

    assert_response :success
    assert_select "[data-paycheck-bridge] [data-paycheck-item]", 3
    assert_select "[data-paycheck-overdue]", 1,
      "one row is past its grace; the in-grace, upcoming and next-period rows are not overdue"
    assert_select "[data-paycheck-bridge] [data-paycheck-item]", text: /Late Gym/ do
      assert_select "[data-paycheck-overdue]", text: I18n.t("bills.paycheck.item_overdue")
    end
  end

  test "the covered bridge lists five bills and folds the rest away" do
    @family.accounts.where(accountable_type: "Depository").update_all(balance: 50_000)
    declare_income(name: "Frito Lay", amount: -1200, payday: Date.current + 5)
    7.times do |index|
      declare_bill(name: "Bill #{index}", amount: 100 + index, due: Date.current + 1 + (index % 3))
    end

    get bills_url(view: "paycheck")

    assert_response :success
    assert_select "[data-paycheck-bridge]" do
      assert_select "[data-paycheck-item]", 7
      assert_select "details [data-paycheck-item]", 2
      assert_select "details summary", text: /#{Regexp.escape(I18n.t("bills.paycheck.bridge_show_more", count: 2))}/
    end
  end

  test "the covered bridge reports what is left after its bills" do
    @family.accounts.where(accountable_type: "Depository").update_all(balance: 5_000)
    declare_income(name: "Frito Lay", amount: -1200, payday: Date.current + 5)
    declare_bill(name: "Curbside Cuts", amount: 150, due: Date.current + 2)

    get bills_url(view: "paycheck")

    assert_response :success
    bridge = RecurringTransaction::PaycheckPlanner.new(@family, user: @user).plan.find(&:bridge?)
    left = I18n.t("bills.paycheck.bridge_left", amount: money_string(bridge.cash_after_obligations))

    assert_select "[data-paycheck-bridge]" do
      assert_select "*", text: left
      assert_select "[role=img][aria-label]", 1
    end
    assert_no_match I18n.t("bills.paycheck.review_plan"), response.body,
      "the covered strip sits inside the plan, so a link back to the plan goes nowhere new"
  end

  private

    def declare_scheduled_income(frequency:, weekday: nil, day_of_month: nil)
      series = @family.recurring_transactions.create!(
        name: "Payday", account: accounts(:depository), amount: -1200,
        currency: "USD", status: "active", bill_type: "income", manual: true,
        dedup_scope: "payday--1200", last_occurrence_date: 1.week.ago.to_date,
        next_expected_date: Date.current,
        expected_day_of_month: day_of_month || Date.current.day
      )
      series.recurrence_rules.create!(frequency: frequency, interval: 1,
                                      weekday: weekday, day_of_month: day_of_month)
      # Occurrences generate on create, before the rule exists, so a series
      # built rule-last starts out on the fallback monthly cadence.
      series.recurring_occurrences.destroy_all
      RecurringTransaction::OccurrenceGenerator.new(series.reload).generate!
      series
    end

    def declare_weekly_bill
      series = @family.recurring_transactions.create!(
        name: "Rent", account: accounts(:depository), amount: 400,
        currency: "USD", status: "active", bill_type: "bill", manual: true,
        dedup_scope: "rent-400", last_occurrence_date: 1.week.ago.to_date,
        next_expected_date: Date.current, expected_day_of_month: Date.current.day
      )
      series.recurrence_rules.create!(frequency: "weekly", interval: 1,
                                      weekday: Date.current.wday)
      series.recurring_occurrences.destroy_all
      RecurringTransaction::OccurrenceGenerator.new(series.reload).generate!
      series
    end

    # A declared income series anchored to a specific payday, which is what the
    # planner slices periods by.
    def declare_income(name:, amount:, payday:)
      @family.recurring_transactions.create!(
        name: name, account: accounts(:depository), amount: amount, currency: "USD",
        bill_type: "income", expected_day_of_month: payday.day, anchor_date: payday,
        last_occurrence_date: payday, next_expected_date: payday, status: "active", manual: true
      )
    end

    # A declared bill anchored to a specific due date. create_bill defaults to
    # today, which is fine for the overview but puts every bill in the leading
    # window here, where the whole point is which period a bill lands in.
    def declare_bill(name:, amount:, due:)
      @family.recurring_transactions.create!(
        name: name, account: accounts(:depository), amount: amount, currency: "USD",
        dedup_scope: amount.to_s, bill_type: "bill",
        expected_day_of_month: due.day, anchor_date: due,
        last_occurrence_date: due, next_expected_date: due, status: "active", manual: true
      )
    end

    def money_string(amount)
      ApplicationController.helpers.format_money(Money.new(amount, @family.currency))
    end

    # A bill due six days ago, snoozed a week: the one snooze the app offers.
    def snoozed_late_bill
      late = 6.days.ago.to_date
      bill = create_bill(name: "Late Co", amount: 30, expected_day_of_month: late.day,
                         last_occurrence_date: 2.months.ago.to_date, next_expected_date: late)
      occurrence = bill.recurring_occurrences.open_status.order(:due_on).first
      occurrence.snooze!(Date.current + 7)
      occurrence
    end

    def create_transaction_entry(name:, amount:, date:, account: accounts(:depository))
      account.entries.create!(
        date: date, amount: amount, currency: "USD", name: name,
        entryable: Transaction.new
      )
    end

    def create_suggested(name:, account:, amount: 15, bill_type: "bill")
      @family.recurring_transactions.create!(
        name: name, account: account, amount: amount, currency: "USD",
        dedup_scope: name, expected_day_of_month: 5,
        last_occurrence_date: 1.month.ago.to_date,
        next_expected_date: Date.current,
        status: "suggested", manual: false, bill_type: bill_type
      )
    end

    # What a row asks for: the drawer variant, fetched into the drawer frame.
    def get_bill_drawer(bill, **params)
      get bill_url(bill, display: "drawer", **params), headers: { "Turbo-Frame" => "drawer" }
    end

    def create_bill(name:, amount:, **overrides)
      @family.recurring_transactions.create!({
        account: accounts(:depository),
        name: name,
        amount: amount,
        # Defaults to the amount so same-name test bills (separate
        # subscription tiers) coexist under the amount-free identity indexes,
        # the same way the detector stamps a second series for one identifier.
        dedup_scope: amount.to_s,
        currency: "USD",
        expected_day_of_month: Date.current.day,
        last_occurrence_date: 1.month.ago.to_date,
        next_expected_date: Date.current,
        status: "active"
      }.merge(overrides))
    end
end
