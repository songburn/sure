require "test_helper"

# What moved into Reports when the app began to open on the operations: spending day by day,
# income and expenses as bars, the cash flow. And one rule for refunds in every figure.
class ReportsFromHomeTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    @user = users(:empty)
    @family = @user.family
    @user.update!(onboarded_at: Time.current)
    @account = @family.accounts.create!(name: "Cash", balance: 0, currency: @family.currency, accountable: Depository.new, owner: @user)
    @clothes = @family.categories.create!(name: "Clothes", color: "#4da568")
    @salary = @family.categories.create!(name: "Salary", color: "#61c9ea")
    sign_in @user
    travel_to Time.zone.local(2026, 12, 10, 12)
  end

  test "a refund lowers the spending of its category in every figure" do
    book 500, "2026-11-05", @clothes
    book(-4000, "2026-12-01", @salary)
    book 500, "2026-12-02", @clothes
    book(-200, "2026-12-08", @clothes)

    get reports_path

    assert_response :success
    assert_equal [ "$4,000", "$300", "$3,700" ], css_select("[data-testid=summary-figure] .text-primary, [data-testid=summary-figure] .text-success").map { |node| node.text.strip }.grep(/\A\$/).first(3)
    assert_select "[data-testid=daily-spending]", text: /\$300/
    assert_equal 300, data("spending-chart").fetch("current").last.fetch("value")
    assert_equal [ 4000, 300 ], data("bar-chart").last.values_at("income", "expense")
    assert_equal [ "$4,000", "$300", "$3,700" ], css_select("[data-testid=months-phone] tbody tr").first.css("td").map { |cell| cell.text.strip }
    assert_equal({ "Salary" => 4000, "Clothes" => 300 }, flow.slice("Salary", "Clothes"))
    assert_select "[data-testid=breakdown-phone]", text: /Clothes.*300\.00/m
  end

  test "a month with nothing but a refund says so without falling over" do
    book 500, "2026-11-05", @clothes
    book(-200, "2026-12-08", @clothes)

    get reports_path

    assert_response :success
    assert_equal [ 0, -200 ], data("bar-chart").last.values_at("income", "expense")
    assert_equal 200, flow.fetch("Clothes")
    get print_reports_path(period_type: :monthly, start_date: "2026-12-01", end_date: "2026-12-31")
    assert_response :success
  end

  test "a purchase and a refund that cancel each other out leave no spending" do
    food = @family.categories.create!(name: "Food")
    book 300, "2026-11-05", @clothes
    book 200, "2026-12-02", food
    book(-200, "2026-12-08", @clothes)

    get reports_path
    assert_response :success
    assert_equal [ 0, 0 ], data("bar-chart").last.values_at("income", "expense")
    get print_reports_path(period_type: :monthly, start_date: "2026-12-01", end_date: "2026-12-31")
    assert_response :success
  end

  test "the charts write their amounts in the language of the app" do
    book 100, "2026-11-05", @clothes
    book 100, "2026-12-05", @clothes
    get reports_path
    %w[spending bar sankey].each do |chart|
      assert_select "[data-controller='#{chart}-chart'][data-#{chart}-chart-locale-value='#{I18n.locale}']"
    end
  end

  test "the exported table counts refunds the same way" do
    book 500, "2026-12-02", @clothes
    book(-200, "2026-12-08", @clothes)

    get export_transactions_reports_path(format: :csv, period_type: :monthly, start_date: "2026-12-01", end_date: "2026-12-31")

    assert_response :success
    clothes = response.body.lines.grep(/Clothes/)
    assert_equal 1, clothes.size
    assert_match(/300/, clothes.sole)
  end

  test "a month is shown among the half year it ends, without the empty months before the first" do
    book 10, "2026-10-05", @clothes
    book 10, "2026-12-05", @clothes

    get reports_path

    assert_equal [ "Oct 2026", "Nov 2026", "Dec 2026" ], data("bar-chart").pluck("label")
    assert_select "[data-testid=months-phone] tbody tr", count: 3
  end

  test "all time is shown by year" do
    book 10, "2023-10-05", @clothes
    book 10, "2026-12-05", @clothes

    get reports_path(period_type: :all_time)

    assert_equal %w[2023 2024 2025 2026], data("bar-chart").pluck("label")
  end

  test "spending by day is for a month only" do
    book 10, "2026-12-05", @clothes

    get reports_path
    assert_select "[data-section-key=daily_spending]", count: 1
    assert_select "[data-section-key=cash_flow]", count: 1

    get reports_path(period_type: :ytd)
    assert_select "[data-section-key=daily_spending]", count: 0
    assert_select "[data-section-key=cash_flow]", count: 1
  end

  test "the usual sum is said once" do
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => true))
    (6..12).each { |month| book 10 * month, Date.new(2026, month, 2), @clothes }

    get reports_path
    assert_select "[data-section-key=daily_spending]", text: /#{I18n.t("reports.compact.normal_so_far")}/
    assert_select "[data-section-key=transactions_breakdown]", text: /#{I18n.t("reports.compact.normal_so_far")}/, count: 0
  end

  test "a trip has neither a usual course nor a cash flow" do
    tag = @family.tags.create!(name: "Trip")
    create_transaction(account: @account, date: "2026-12-02", amount: 50, category: @clothes, tags: [ tag ])

    get reports_path(filter_tag_ids: [ tag.id ])

    assert_response :success
    assert_select "[data-section-key=transactions_breakdown]", count: 1
    %w[daily_spending cash_flow].each { |key| assert_select "[data-section-key=#{key}]", count: 0 }
  end

  test "the new sections take their place in an order saved before them" do
    @user.update!(preferences: @user.preferences.to_h.merge(
      "reports_section_order" => %w[investment_performance trends_insights transactions_breakdown net_worth]))
    book 10, "2026-11-05", @clothes
    book 10, "2026-12-05", @clothes

    get reports_path

    # Spending by day opens the page, the flow follows income and expenses or what comes after it.
    assert_equal %w[daily_spending trends_insights transactions_breakdown cash_flow],
      css_select("[data-section-key]").pluck("data-section-key") - %w[investment_performance]
  end

  private
    def book(amount, date, category)
      create_transaction(account: @account, date: date, amount: amount, category: category)
    end

    def data(controller)
      JSON.parse(css_select("[data-controller=#{controller}]").first["data-#{controller}-data-value"])
    end

    def flow
      data("sankey-chart").fetch("nodes").to_h { |node| [ node["name"], node["value"] ] }
    end
end
