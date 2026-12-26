require "test_helper"

class ReportsCategoryMonthsPageTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    travel_to Date.new(2026, 12, 20)
    sign_in @user = users(:family_admin)
    @family = @user.family
    @family.accounts.each { |account| account.entries.destroy_all }
    @account = accounts(:depository)
    @food = @family.categories.create!(name: "Food", color: "#a74d03")
    @cafe = @family.categories.create!(name: "Cafe", parent: @food)
    spend 30, "2026-10-05", @food
    spend 70, "2026-10-06", @cafe
    spend 60, "2026-11-07", @cafe
  end

  test "from a quarter on a category opens its months, on a phone and in the table" do
    get reports_path(period_type: :quarterly)

    [ "[data-testid=breakdown-phone]", "#breakdown-expense-detail-0" ].each do |place|
      assert_select "#{place} [data-testid=category-months]", count: 1 do
        assert_select "[data-category-months-target=columns] > button", count: 3
        assert_select "button[aria-label=?]", "October 2026: $100"
        assert_select "a[data-category-months-target=link]", text: /Cafe.*\$130.*81%/m
        assert_select "div", text: /No subcategory\s*\$30\s*19%/
        assert_select "p", text: /Average \$80 a month/
      end
    end
    assert_select "tr[data-subcategory-of=?]", @food.id, count: 1
  end

  test "each column has its own amounts and dates" do
    get reports_path(period_type: :quarterly)

    views = JSON.parse(css_select("[data-testid=category-months]").first["data-category-months-views-value"])
    assert_equal [ [ "$130", "81%" ], [ "$30", "19%" ] ], views[0]["parts"]
    assert_equal [ [ "$70", "70%" ], [ "$30", "30%" ] ], views[1]["parts"]
    assert_equal [ "2026-11-01", "2026-11-30" ], views[2].values_at("start", "finish")
  end

  test "money back lowers the month it came in" do
    spend(-20, "2026-11-08", @cafe)
    get reports_path(period_type: :quarterly)

    assert_select "[data-testid=breakdown-phone] button[aria-label=?]", "November 2026: $40"
  end

  test "a month's report stays a plain list" do
    spend 10, "2026-12-02", @food
    get reports_path(period_type: :monthly)

    assert_select "[data-testid=breakdown-phone]"
    assert_select "[data-testid=category-months]", count: 0
    assert_select "[data-controller=row-expander]", count: 0
  end

  test "income has no months" do
    spend(-500, "2026-11-01", @family.categories.create!(name: "Salary"))
    get reports_path(period_type: :quarterly)

    assert_select "#breakdown-income"
    assert_select "#breakdown-income [data-testid=category-months]", count: 0
  end

  test "a period of years has a column a year" do
    spend 15, "2024-02-03", @food
    get reports_path(period_type: :all_time)

    assert_select "[data-testid=breakdown-phone] [data-category-months-target=columns] > button", count: 3
    assert_select "[data-testid=breakdown-phone] button[aria-label=?]", "2026: $160"
  end

  test "upstream's trend by category is not shown" do
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => true))
    get reports_path(period_type: :last_6_months, trend_category_ids: [ @food.id ])

    assert_response :success
    assert_select "[data-controller='multi-series-chart']", count: 0
    assert_select "input[name='trend_category_ids[]'][type=checkbox]", count: 0
  end

  private
    def spend(amount, date, category)
      create_transaction(account: @account, amount: amount, date: Date.parse(date), currency: @family.currency, category: category)
    end
end
