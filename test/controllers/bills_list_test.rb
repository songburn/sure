require "test_helper"

# The payments page: a month at a time, and every regular payment behind one switch.
class BillsListTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 12, 24, 12)
    sign_in @user = users(:family_admin)
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => true))
    @family = @user.family
    @family.recurring_transactions.destroy_all
    ensure_tailwind_build
  end

  test "each payment of the month stands on the page once" do
    bill "Gym", due: Date.new(2026, 12, 30)
    bill "Power", due: Date.new(2026, 12, 18)
    pay bill("Internet", due: Date.new(2026, 12, 5))

    get bills_url

    assert_response :success
    assert_select "main h1", text: I18n.t("bills.index.title")
    assert_equal [ "Power", "Gym", "Internet" ], row_names
    assert_select "details:not([open]) h2", text: I18n.t("bills.month.paid")
    assert_select "[data-testid=payment-row] .text-destructive", text: "6 days overdue, due December 18"
    assert_select "[data-testid=payment-row]", text: /December 30, in 6 days/
  end

  test "rows open the drawer on their own payment" do
    series = bill "Gym", due: Date.new(2026, 12, 30)
    occurrence = series.recurring_occurrences.order(:due_on).first

    get bills_url
    assert_select "a[data-turbo-frame=drawer][data-turbo-prefetch=false][href=?]", bill_path(series, display: "drawer", occurrence: occurrence.id), count: 1

    get bills_url(view: "all")
    assert_select "a[data-turbo-frame=drawer][href=?]", bill_path(series), count: 1
  end

  test "arrows and the picker lead to other months" do
    bill "Gym", due: Date.new(2026, 12, 30)

    get bills_url(month: "2027-01")

    assert_response :success
    assert_select "[data-testid=payments-month] button", text: /January 2027/
    assert_select "[data-testid=payments-month] a[aria-label='#{I18n.t("bills.period.previous")}'][href=?]", bills_path
    assert_select "[data-testid=payments-month] a[aria-label='#{I18n.t("bills.period.next")}'][href=?]", bills_path(month: "2027-02")
    assert_select "[data-testid=payments-month] a[aria-current=true]", text: "Jan"
    assert_select "[data-testid=payments-month] a[href=?]", bills_path(month: "2028-01")
    assert_select "[data-testid=payments-month] a[href=?]", bills_path(month: "2028-02"), count: 0
    assert_select "[data-testid=payment-row]", text: /January 30/
  end

  test "links to the views that are gone still open the page" do
    bill "Gym", due: Date.new(2026, 12, 30)
    bill "Music", due: Date.new(2026, 12, 29), bill_type: "subscription"

    get bills_url(view: "calendar", month: "2027-01")
    assert_select "[data-testid=payments-month] button", text: /January 2027/

    [ { view: "subscriptions" }, { view: "all", q: { bill_type: "subscription" } } ].each do |params|
      get bills_url(params)
      assert_response :success
      assert_equal [ I18n.t("bills.regular.groups.subscriptions"), I18n.t("bills.regular.groups.bills") ], css_select("[data-testid=payments-tray] h2").map { |heading| heading.text.strip }
    end
  end

  test "all regular payments say what they cost together and come back to the same month" do
    bill "Rent", due: Date.new(2026, 12, 28), amount: 900
    bill "Domain", due: Date.new(2027, 3, 9), amount: 120, bill_type: "subscription", frequency: "annual"

    get bills_url(month: "2027-01")
    assert_select "main a[href=?]", bills_path(view: "all", month: "2027-01"), text: /#{I18n.t("bills.list.all_regular")}\s+2/

    get bills_url(view: "all", month: "2027-01")
    assert_response :success
    assert_select "main header", text: /\$910\.00/
    assert_select "main header", text: /\$10,920\.00 a year/
    assert_select "main a[aria-current=true][href=?]", bills_path(month: "2027-01")
    assert_select "[data-testid=payment-row]", text: /Domain\s+Next March 9.*\$120\.00\s+once a year/m
  end

  test "a rise in price, a trial and an operation to check are said in the payment's own row" do
    risen = bill "Video", due: Date.new(2026, 12, 27), amount: 47
    risen.recurring_price_changes.create!(effective_on: Date.new(2026, 11, 27), previous_amount: 44, new_amount: 47, currency: "USD", source: "detected")
    bill("Music", due: Date.new(2026, 12, 29)).update!(trial_ends_on: Date.new(2026, 12, 29))
    matched = bill "Water", due: Date.new(2026, 12, 24)
    entry = accounts(:depository).entries.create!(date: Date.current, amount: 11, currency: "USD", name: "CITY WATER", entryable: Transaction.new)
    RecurringTransaction::Allocator.new(matched.recurring_occurrences.order(:due_on).first)
                                   .allocate_matched!(entry: entry, state: "suggested", confidence: 0.7, signals: { name: 0.35 })

    get bills_url
    assert_select "[data-testid=payment-row]", text: /Water\s+#{Regexp.escape(I18n.t("bills.row.looks_like", entry: "CITY WATER"))}/
    assert_select "[data-testid=payment-row]", text: /Music\s+Trial until December 29/

    # It opens on the yes or no, not on the bill.
    assert_select "[data-testid=payment-row][data-turbo-frame=drawer][href=?]", recurring_occurrence_path(matched.recurring_occurrences.order(:due_on).first), count: 1

    get bills_url(view: "all")
    assert_select "[data-testid=payment-row] .text-warning", text: "Was $44.00, went up November 27"
  end

  test "the menu holds what is needed rarely" do
    get bills_url

    assert_select "header div[role=menu]" do
      assert_select "a[href=?]", bills_path(view: "paycheck")
      assert_select "a[href=?][data-turbo-frame=modal]", new_recurring_transaction_path(income: true)
      assert_select "form[action=?]", detect_bills_path
      assert_select "form[action=?]", reset_feed_token_bills_path
      assert_select "a[href*='bills_feed']"
      assert_select "form[action=?]", ai_review_bills_path, count: 0
    end
  end

  test "the review with AI needs both consent and a provider" do
    Provider::Registry.stubs(:preferred_llm_provider).returns(Object.new)
    get bills_url
    # It posts into the sidebar's chat and opens the sidebar, or the chat starts unseen.
    assert_select "header div[role=menu] form[action=?] button[data-turbo-frame=sidebar_chat][data-action='app-layout#openRightSidebar']", ai_review_bills_path

    @user.update!(ai_enabled: false)
    get bills_url
    assert_select "form[action=?]", ai_review_bills_path, count: 0
  end

  test "found payments wait in one line, opened only when there is nothing else" do
    found = bill "Climbing", due: Date.new(2026, 12, 30), status: "suggested"

    get bills_url
    assert_select "[data-testid=found-series] details[open]"
    assert_select "a[href=?][data-turbo-method=post]", confirm_recurring_transaction_path(found)
    assert_no_match I18n.t("bills.index.empty.title"), response.body

    bill "Gym", due: Date.new(2026, 12, 30)
    get bills_url
    assert_select "[data-testid=found-series] details:not([open]) summary", text: /1 new bill found/
  end

  test "a family left with dismissed payments only is offered to start again" do
    bill "Old", due: Date.new(2026, 12, 30), status: "ended"

    get bills_url
    assert_match I18n.t("bills.index.empty.title"), response.body

    get bills_url(view: "all")
    assert_select "details:not([open]) h2", text: I18n.t("bills.regular.groups.finished")
  end

  test "a month without payments offers the way back" do
    bill "Insurance", due: Date.new(2027, 2, 2), frequency: "annual"

    get bills_url(month: "2027-01")

    assert_match I18n.t("bills.month.empty"), response.body
    assert_select "main a[href=?]", bills_path, text: "Open December 2026"
  end

  test "a payment declared for a later month opens that month" do
    declare = ->(due) do
      post recurring_transactions_url, params: { recurring_transaction: { name: "Rent #{due}", amount: 900, currency: "USD", first_due_on: due } }
    end

    declare.(Date.new(2027, 1, 21))
    assert_redirected_to bills_path(month: "2027-01")
    follow_redirect!
    assert_select "[data-testid=payment-row]", text: /Rent 2027-01-21/

    declare.(Date.new(2026, 12, 28))
    assert_redirected_to bills_path
  end

  test "the page is in Russian, month and breadcrumb included" do
    @user.update!(locale: "ru")
    bill "Gym", due: Date.new(2026, 12, 30)
    bill "Insurance", due: Date.new(2027, 2, 2), frequency: "annual"

    get bills_url

    assert_select "[data-breadcrumbs]", text: "Платежи"
    assert_select "[data-testid=payments-month] button", text: /декабрь 2026/
    assert_select "[data-testid=payment-row]", text: /30 декабря, через 6 дней/
    assert_select "[data-testid=payment-row]", text: /2 февраля, раз в год/
    assert_no_match(/translation missing/i, response.body)
  end

  test "more payments do not mean more queries" do
    3.times { |index| bill "Bill #{index}", due: Date.new(2026, 12, 25 + index), category: categories(:food_and_drink) }
    get bills_url
    before = [ bills_url, bills_url(view: "all") ].map { |url| count_queries { get url } }

    6.times { |index| bill "More #{index}", due: Date.new(2026, 12, 25 + index), category: categories(:food_and_drink) }
    after = [ bills_url, bills_url(view: "all") ].map { |url| count_queries { get url } }

    assert_equal before, after
  end

  private
    def row_names
      css_select("[data-testid=payment-row] .font-medium.truncate").map { |name| name.text.strip }
    end

    def count_queries(&block)
      count = 0
      # Cached ones count too: the cache outlives a request here, and which ones hit it is chance.
      counter = ->(*, payload) { count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record", &block)
      count
    end

    def pay(series)
      RecurringTransaction::Allocator.new(series.recurring_occurrences.order(:due_on).first).mark_paid!(paid_on: Date.current)
    end

    def bill(name, due:, amount: 10, frequency: nil, **attributes)
      series = @family.recurring_transactions.new({
        name: name, account: accounts(:depository), amount: amount, currency: "USD", dedup_scope: name,
        expected_day_of_month: due.day, anchor_date: due, last_occurrence_date: due, next_expected_date: due,
        status: "active", manual: true
      }.merge(attributes))
      RecurringTransaction::FrequencyPreset.apply(series, preset: frequency, day_of_month: due.day, month_of_year: due.month) if frequency
      series.save!
      series
    end
end
