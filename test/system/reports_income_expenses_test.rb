require "application_system_test_case"

class ReportsIncomeExpensesTest < ApplicationSystemTestCase
  include EntriesTestHelper

  SECTION = "[data-section-key='trends_insights']".freeze

  setup do
    [ Date.current, 1.month.ago.to_date ].each { |date| create_transaction(account: accounts(:depository), amount: 40, date: date, category: categories(:food_and_drink)) }
    sign_in users(:family_admin)
    visit reports_path
  end

  teardown { page.execute_script("localStorage.clear()") rescue nil }

  test "the months are shown as bars or as a table, and the choice is remembered" do
    within SECTION do
      assert_selector "summary button", count: 2
      assert_selector "[data-controller='bar-chart'] svg"
      assert_no_selector "table"

      click_button I18n.t("reports.compact.views.table")
      assert_selector "table", text: I18n.l(Date.current.beginning_of_month, format: :short_month_year)
      assert_no_selector "[data-controller='bar-chart']"
    end

    visit reports_path
    within SECTION do
      assert_selector "table"

      # The chart began hidden, without a size; it is drawn once it has one.
      click_button I18n.t("reports.compact.views.chart")
      assert_no_selector "table"
      assert_selector "[data-controller='bar-chart'] svg rect"
    end
    chart = find("#{SECTION} [data-controller='bar-chart']")
    wait_until { page.evaluate_script("Number(arguments[0].querySelector('svg').getAttribute('width')) === arguments[0].clientWidth", chart) }
    assert page.evaluate_script("Number(arguments[0].querySelector('svg').getAttribute('width')) === arguments[0].clientWidth", chart)
  end

  test "a closed section has nothing to choose" do
    within SECTION do
      assert_selector "summary button", count: 2
      find("h2").click
      assert_no_selector "summary button"
    end
  end
end
