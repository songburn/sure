require "application_system_test_case"
require "ostruct"

# Bills is used on a phone, and the app is installable as a PWA, so "fits a
# phone" is a correctness property rather than a polish one.
#
# The row used to carry a date column, an icon, an amount, a Details button and
# a pay action, all shrink-0. At 375px those added up to more than the row was
# wide, so the bill's own name collapsed to nothing AND the row still
# overflowed. Because <main> is `overflow-y-auto`, the CSS overflow spec
# computes its overflow-x to `auto` too, which turned one wide row into a
# whole page that scrolled sideways.
class BillsMobileTest < ApplicationSystemTestCase
  PHONE = [ 375, 812 ].freeze

  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
    @family = @user.family
    page.driver.browser.manage.window.resize_to(*PHONE)
  end

  teardown do
    page.driver.browser.manage.window.resize_to(1400, 1400)
  end

  test "no Bills view scrolls sideways on a phone" do
    # The income plan's AI chips render only with consent plus a provider, so
    # without this it would be measured without a whole strip it can carry.
    Provider::Registry.stubs(:preferred_llm_provider).returns(OpenStruct.new)
    use_ai_routes

    # A long name, a five-figure amount and a note: the row at its widest.
    bill = @family.recurring_transactions.create!(
      name: "Watson Property Management Company LLC",
      account: accounts(:depository), amount: 12_450.75, currency: "USD",
      notes: "Account 4821, on the Amex",
      expected_day_of_month: Date.current.day, anchor_date: Date.current,
      last_occurrence_date: Date.current, next_expected_date: Date.current,
      status: "active", manual: true, payment_url: "https://example.com/pay"
    )

    # Without declared income the Paycheck view is an empty state, so the view
    # nominally covered here was never the one that renders periods, heroes
    # and allocation bars.
    payday = Date.current + 3
    @family.recurring_transactions.create!(
      name: "Frito Lay Bakersfield Payroll", account: accounts(:depository),
      amount: -1840, currency: "USD", bill_type: "income",
      expected_day_of_month: payday.day, anchor_date: payday,
      last_occurrence_date: payday, next_expected_date: payday,
      status: "active", manual: true
    )

    # What detection found: a long name fighting two buttons for a row.
    @family.recurring_transactions.create!(
      name: "Neighborhood Fitness and Racquet Club Membership",
      account: accounts(:depository), amount: 89.99, currency: "USD",
      expected_day_of_month: Date.current.day, anchor_date: Date.current,
      last_occurrence_date: Date.current, next_expected_date: Date.current + 1.month,
      status: "suggested", occurrence_count: 3
    )

    %w[month paycheck all].each do |view|
      visit view == "month" ? bills_url : bills_url(view: view)

      # The widest optional strips have to actually be on the page for the
      # measurement to mean anything.
      if view == "month"
        find("summary", text: I18n.t("bills.list.found", count: 1)).click
        assert_text "Neighborhood Fitness and Racquet Club Membership"
      end
      assert_text I18n.t("bills.ai_prompts.due_before_paycheck") if view == "paycheck"

      assert_no_horizontal_scroll("the #{view} view")
    end

    # A bill visited directly: its drawer over the month, with the chart and
    # the per-year totals loaded into it. Every section opened, or a closed one
    # would hide whatever it pushes sideways.
    visit bill_url(bill)
    within("dialog[open]") do
      assert_selector "h2", text: bill.display_name
      scroll_to find("turbo-frame[src*='display=history']")
      assert_text(/#{I18n.t("bills.detail.history_title")}/i)
      all("details:not([open]) > summary").each(&:click)
      assert_text bill.notes
    end
    assert_no_horizontal_scroll("the bill drawer")

    # The reserved list is behind a disclosure, so its rows are only ever
    # measured with it open.
    visit bills_url(view: "paycheck")
    assert_text I18n.t("bills.paycheck.reserved_ahead")
    all("summary", text: I18n.t("bills.paycheck.reserved_ahead")).each(&:click)
    assert_no_horizontal_scroll("the paycheck view with reserved amounts open")

    # And a bill opened in its drawer.
    visit bills_url
    find("a[data-turbo-frame='drawer']", text: bill.display_name, match: :first).click
    within("dialog[open]") do
      assert_selector "h2", text: bill.display_name
      # A phone has no Esc key, so the way out has to be on screen.
      assert_selector "button[aria-label='#{I18n.t("ds.dialog.close")}']", visible: true
    end
    assert_no_horizontal_scroll("the bill drawer")
  end

  # Rows are padded 12px in a narrow list and 16px in a wide one, where the
  # category stands in words instead of a circle. Review rows must show their
  # full text and put their buttons below it on a phone.
  test "rows fit the width of the list and review rows read in full on a phone" do
    bill = @family.recurring_transactions.create!(
      name: "Verizon Wireless", account: accounts(:depository), amount: 95, currency: "USD",
      expected_day_of_month: Date.current.day, anchor_date: Date.current,
      last_occurrence_date: Date.current, next_expected_date: Date.current,
      status: "active", manual: true
    )
    RecurringAllocation.create!(
      recurring_occurrence: bill.recurring_occurrences.order(:due_on).first,
      state: :suggested, source: :auto_matched,
      allocated_amount: 95, currency: "USD", paid_on: Date.current
    )
    @family.recurring_transactions.create!(
      name: "Neighborhood Fitness Club", account: accounts(:depository), amount: 89.99, currency: "USD",
      expected_day_of_month: Date.current.day, anchor_date: Date.current,
      last_occurrence_date: Date.current, next_expected_date: Date.current + 1.month,
      status: "suggested", occurrence_count: 3
    )

    # Chrome will not shrink a window below ~500px, which leaves these lists
    # just past @md. Emulate the phone itself.
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: PHONE[0], height: PHONE[1], deviceScaleFactor: 1, mobile: true)
    visit bills_url
    assert_text I18n.t("bills.row.looks_like", entry: I18n.t("bills.index.suggestion_unknown_entry"))
    find("summary", text: I18n.t("bills.list.found", count: 1)).click
    assert_text "Neighborhood Fitness Club"

    assert_bill_row_padding 12
    assert_no_selector "[data-testid=payment-row]", text: Category.uncategorized.name

    [ "Neighborhood Fitness Club" ].each do |text|
      layout = page.evaluate_script(<<~JS, text)
        ((text) => {
          const p = [...document.querySelectorAll("#main p")].find((el) => el.textContent.trim() === text);
          const button = p.closest(".py-3").querySelector("a, button");
          return {
            clipped: p.scrollWidth > p.clientWidth,
            below: button.getBoundingClientRect().top >= p.getBoundingClientRect().bottom
          };
        })(arguments[0])
      JS
      assert_not layout["clipped"], "#{text.inspect} is truncated"
      assert layout["below"], "the buttons for #{text.inspect} should sit under the text"
    end

    # Give the list itself enough width, not just the viewport.
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    page.driver.browser.manage.window.resize_to(1920, 1400)
    visit bills_url
    assert_text bill.display_name
    assert_bill_row_padding 16
    assert_selector "[data-testid=payment-row]", text: Category.uncategorized.name

    # The row with an operation to check opens on the question, one tap from its answer.
    find("[data-testid=payment-row]", text: bill.display_name).click
    within("dialog[open]") { click_on I18n.t("recurring_occurrences.show.link_payment") }
    assert_text I18n.t("bills.month.all_paid")
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  # A green overflow assertion proves nothing unless it can go red, and this
  # one measures a property that is zero on most pages by accident. So: force
  # an overflow and confirm the measurement sees it.
  test "the overflow check actually detects overflow" do
    visit bills_url
    assert_no_horizontal_scroll("the month")

    page.execute_script(<<~JS)
      const wide = document.createElement("div");
      wide.style.width = "3000px";
      wide.style.height = "1px";
      document.querySelector("#main").appendChild(wide);
    JS

    assert_raises(Minitest::Assertion) { assert_no_horizontal_scroll("a deliberately wide element") }
  end

  # The same proof for a drawer, which sits outside #main where the document
  # measurement cannot see it.
  test "the overflow check sees inside an open drawer" do
    bill = @family.recurring_transactions.create!(
      name: "CITY WATER", account: accounts(:depository), amount: 80, currency: "USD",
      expected_day_of_month: Date.current.day, anchor_date: Date.current,
      last_occurrence_date: Date.current, next_expected_date: Date.current,
      status: "active", manual: true
    )
    visit recurring_occurrence_url(bill.recurring_occurrences.order(:due_on).first)
    assert_no_horizontal_scroll("the payment drawer")

    page.execute_script(<<~JS)
      const wide = document.createElement("div");
      wide.style.width = "3000px";
      wide.style.height = "1px";
      document.querySelector("dialog[open] [data-DS--dialog-target='content'] > .overflow-auto").appendChild(wide);
    JS

    assert_raises(Minitest::Assertion) { assert_no_horizontal_scroll("a deliberately wide drawer") }
  end

  test "the payment drawer is escapable on a phone" do
    bill = @family.recurring_transactions.create!(
      name: "CITY WATER", account: accounts(:depository), amount: 80, currency: "USD",
      expected_day_of_month: Date.current.day, anchor_date: Date.current,
      last_occurrence_date: Date.current, next_expected_date: Date.current,
      status: "active", manual: true
    )
    occurrence = bill.recurring_occurrences.order(:due_on).first

    visit recurring_occurrence_url(occurrence)

    # DS::Dialog hides its own close button below lg when responsive, which
    # leaves Esc and a 12px gutter tap as the only ways out. A phone has no Esc
    # key, so this surface renders its own.
    within("dialog") do
      assert_selector "button[aria-label='#{I18n.t("ds.dialog.close")}']", visible: true
    end
    assert_no_horizontal_scroll("the payment drawer")
  end

  # The row says why the payment matters; the drawer spells the verb out.
  test "a row carries no verb, and tapping it opens the drawer with one" do
    [ [ "CITY WATER", nil ], [ "COMCAST", "https://pay.example.com" ] ].each do |name, payment_url|
      @family.recurring_transactions.create!(
        name: name, account: accounts(:depository), amount: 80, currency: "USD",
        expected_day_of_month: Date.current.day, anchor_date: Date.current,
        last_occurrence_date: Date.current, next_expected_date: Date.current,
        status: "active", manual: true, payment_url: payment_url
      )
    end

    visit bills_url
    assert_text "COMCAST"
    assert_no_link I18n.t("bills.find_payment")
    assert_no_selector "a[href='https://pay.example.com']"

    find("a[data-turbo-frame='drawer']", text: "CITY WATER", match: :first).click
    within("dialog[open]") { assert_link I18n.t("bills.find_payment") }
  end

  private
    def assert_bill_row_padding(expected)
      assert_selector "[data-testid=payment-row]"
      paddings = page.evaluate_script(<<~JS)
        [...document.querySelectorAll("[data-testid=payment-row]")].map((row) => {
          const style = getComputedStyle(row);
          return [style.paddingTop, style.paddingRight, style.paddingBottom, style.paddingLeft].map(parseFloat);
        })
      JS
      assert_equal [ [ expected ] * 4 ], paddings.uniq, "bill rows must use #{expected}px padding on every side"
    end

    # The document must never be wider than the viewport, and neither must the
    # scroll container inside it. An open drawer sits outside #main, in a scroll
    # container of its own.
    def assert_no_horizontal_scroll(label)
      overflow = page.evaluate_script(<<~JS)
        (() => {
          const main = document.querySelector("#main");
          const drawer = document.querySelector("dialog[open] [data-DS--dialog-target='content'] > .overflow-auto");
          return {
            doc: document.documentElement.scrollWidth - document.documentElement.clientWidth,
            main: main ? main.scrollWidth - main.clientWidth : 0,
            drawer: drawer ? drawer.scrollWidth - drawer.clientWidth : 0
          };
        })()
      JS

      assert_operator overflow["doc"], :<=, 1, "#{label} scrolls the document sideways"
      assert_operator overflow["main"], :<=, 1, "#{label} scrolls its main content sideways"
      assert_operator overflow["drawer"], :<=, 1, "#{label} scrolls its drawer sideways"
    end
end
