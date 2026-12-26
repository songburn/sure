require "application_system_test_case"

class ReportsCategoryMonthsTest < ApplicationSystemTestCase
  include EntriesTestHelper

  setup do
    family = users(:family_admin).family
    @food = family.categories.create!(name: "Months Food", color: "#a74d03")
    cafe = family.categories.create!(name: "Months Cafe", parent: @food)
    @month = 2.months.ago.to_date.beginning_of_month
    create_transaction(account: accounts(:depository), date: @month + 4.days, amount: 3000, category: @food)
    create_transaction(account: accounts(:depository), date: @month + 5.days, amount: 1000, category: cafe)
    create_transaction(account: accounts(:depository), date: @month + 35.days, amount: 500, category: cafe)
    sign_in users(:family_admin)
  end

  teardown { page.execute_script("localStorage.clear()") rescue nil }

  test "in the table the months take the place of the subcategories, and a column gives its amounts" do
    open_list
    toggle = find("button[aria-label='#{I18n.t("reports.compact.by_month", category: "Months Food")}']")
    assert_selector "tr[data-subcategory-of='#{@food.id}']", text: "Months Cafe"

    toggle.click
    assert_no_selector "tr[data-subcategory-of='#{@food.id}']"
    assert_month_can_be_chosen

    toggle.click
    assert_selector "tr[data-subcategory-of='#{@food.id}']"
    assert_no_selector "[data-testid='category-months']"
  end

  test "on a phone the months are inside the open category" do
    page.driver.browser.manage.window.resize_to(500, 900)
    open_list
    find("[data-testid='breakdown-phone'] summary", text: "Months Food").click

    assert_month_can_be_chosen
  ensure
    page.driver.browser.manage.window.resize_to(1400, 1400)
  end

  private
    def open_list
      visit reports_path(period_type: :last_6_months)
      within("section[data-section-key='transactions_breakdown']") { click_button I18n.t("reports.compact.views.list") }
    end

    def assert_month_can_be_chosen
      name = I18n.l(@month, format: :month_year)
      within "[data-testid='category-months']" do
        assert_selector "a", text: /Months Cafe\s*\$1,500\s*33%/

        column = find("button[aria-label='#{name}: $4,000']")
        column.click
        assert_equal "true", column["aria-pressed"]
        assert_equal "rgba(0, 0, 0, 0)", column.style("outline-color")["outline-color"]
        assert_text "#{name}: $4,000"
        assert_selector "a", text: /Months Cafe\s*\$1,000\s*25%/
        assert_includes URI.decode_www_form_component(find("a", text: "Months Cafe")["href"]), "q[start_date]=#{@month}"

        column.click
        assert_selector "a", text: /Months Cafe\s*\$1,500\s*33%/
        assert_includes find("a", text: "Months Cafe")["href"], I18n.l(5.months.ago.to_date.beginning_of_month, format: "%Y-%m-%d")
      end
    end
end
