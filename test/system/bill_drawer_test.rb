require "application_system_test_case"

# A bill opens the way a transaction or a budget category does: in the drawer,
# over the list. Closing it has to put keyboard focus back on the row, or every
# bill someone checks sends them back to the top of the page.
class BillDrawerTest < ApplicationSystemTestCase
  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))

    # Overdue, so its window has the button «Paid».
    due = 6.days.ago.to_date
    @bill = bill = @user.family.recurring_transactions.create!(
      name: "City Water", account: accounts(:depository), amount: 80, currency: "USD",
      expected_day_of_month: due.day, last_occurrence_date: 2.months.ago.to_date,
      next_expected_date: due, status: "active"
    )
    overdue = bill.recurring_occurrences.detect(&:overdue?)
    @row_link = "a[data-turbo-frame='drawer'][href='#{bill_path(bill, occurrence: overdue.id)}']"
  end

  # The inline expansion used to push everything below it down the page. The
  # drawer opens over the list, so closing it leaves the row where it was.
  test "on a phone, a row opens its drawer, and closing it puts focus back on the row where it was" do
    # Enough rows above it that the list scrolls, or "where it was" is a
    # position nothing could have moved.
    due = 8.days.ago.to_date
    12.times do |i|
      @user.family.recurring_transactions.create!(
        name: "Another bill #{i}", account: accounts(:depository), amount: 20 + i, currency: "USD",
        expected_day_of_month: due.day, last_occurrence_date: 2.months.ago.to_date,
        next_expected_date: due, status: "active"
      )
    end
    page.driver.browser.manage.window.resize_to(375, 812)
    visit bills_url
    row = find(@row_link)
    scroll_to row, align: :center
    assert_operator page.evaluate_script("document.querySelector('#main').scrollTop"), :>, 0
    top = row.evaluate_script("this.getBoundingClientRect().top")

    row.click
    within("dialog[open]") do
      assert_selector "h2", text: "City Water"
      click_on I18n.t("ds.dialog.close")
    end

    assert_no_selector "dialog[open]"
    assert_selector @row_link, focused: true
    assert_equal top, row.evaluate_script("this.getBoundingClientRect().top"), "the list moved"
  ensure
    page.driver.browser.manage.window.resize_to(1400, 1400)
  end

  # A pasted link, a new tab or a notification has no list to open the drawer
  # over, so the list renders around it. Closing it leaves the list.
  test "a bill visited directly opens its drawer over the list" do
    visit bill_url(@bill)

    within("dialog[open]") do
      assert_selector "h2", text: "City Water"
      click_on I18n.t("ds.dialog.close")
    end

    assert_no_selector "dialog[open]"
    assert_selector @row_link
  end

  # The window stays open for the way back, and the list behind it is brought up to date.
  test "paid is said in the window, taken back there, and skipped from its menu" do
    entries = accounts(:depository).entries
    visit bills_url
    find(@row_link).click

    within("dialog[open]") do
      click_on I18n.t("bills.window.pay")
      assert_selector "[data-testid=payment-outcome]"
      assert_no_button I18n.t("bills.window.pay")
    end
    assert_equal 1, entries.where(name: "City Water").count
    assert_no_selector "[data-testid=payment-row] .text-destructive", text: /overdue/

    within("dialog[open]") do
      click_on I18n.t("bills.window.undo")
      assert_button I18n.t("bills.window.pay")
      assert_no_selector "[data-testid=payment-outcome]"
    end
    assert_equal 0, entries.where(name: "City Water").count

    within("dialog[open]") do
      find("#payment_menu [data-DS--menu-target='button']").click
      find("[role=menuitem]", text: /\ASkip /).click
      assert_selector "[data-testid=payment-outcome]", text: /skipped/
    end

    # The list was replaced under the window, so focus returns to the page, not to a row that is gone.
    page.send_keys(:escape)
    assert_no_selector "dialog[open]"
    assert_selector "[data-testid=payment-row]", text: "City Water"
  end

  test "an operation is picked from the menu, and parted in its own window" do
    entry = accounts(:depository).entries.create!(date: 3.days.ago.to_date, amount: 71, currency: "USD", name: "CITY WATER 0042", entryable: Transaction.new)
    visit bills_url
    find(@row_link).click

    within("dialog[open]") do
      find("#payment_menu [data-DS--menu-target='button']").click
      find("[role=menuitem]", text: I18n.t("bills.window.pick")).click
      assert_field "q"
      assert_no_selector "[role=menuitem]"
      fill_in "q", with: "nothing like it"
      assert_text I18n.t("bills.window.pick_nothing_found")
      fill_in "q", with: "0042"
      click_on "CITY WATER 0042"
      within("[data-testid=payment-outcome]") { assert_even_gaps I18n.t("bills.window.undo") }
      find("[data-testid=payment-history] a[href='#{entry_path(entry)}']").click
    end

    assert_field "entry[name]", with: "CITY WATER 0042"
    payments = find("[data-testid=operation-payments]", visible: :all)
    payments.find(:xpath, "ancestor::details[1]").find("summary").click unless payments.visible?
    within("[data-testid=operation-payments]") do
      assert_even_gaps I18n.t("bills.window.detach")
      click_on I18n.t("bills.window.detach")
      assert_text I18n.t("bills.window.detached")
      click_on I18n.t("bills.window.undo")
      assert_button I18n.t("bills.window.detach")
    end
    assert_equal 1, entry.recurring_allocations.count
  end

  test "a payment in the history opens its operation" do
    due = 2.months.ago.to_date
    occurrence = @bill.recurring_occurrences.create!(family: @user.family, original_due_on: due, due_on: due, currency: "USD")
    entry = accounts(:depository).entries.create!(date: due, amount: 80, currency: "USD", name: "CITY WATER 0042", entryable: Transaction.new)
    RecurringTransaction::Allocator.new(occurrence).allocate!(entry: entry)

    visit bills_url
    find(@row_link).click
    within("[data-testid=payment-history]") { find("a[href='#{entry_path(entry)}']").click }

    assert_field "entry[name]", with: "CITY WATER 0042"
  end

  private
    # A button at the end of a framed row is equally far from its top, right and bottom edge.
    def assert_even_gaps(name)
      top, right, bottom = evaluate_script(<<~JS, find_button(name))
        (() => {
          const button = arguments[0].getBoundingClientRect()
          const row = arguments[0].closest(".rounded-xl").getBoundingClientRect()
          return [ button.top - row.top, row.right - button.right, row.bottom - button.bottom ]
        })()
      JS
      assert_in_delta top, right, 0.6
      assert_in_delta top, bottom, 0.6
    end
end
