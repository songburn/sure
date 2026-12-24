require "test_helper"

class PeriodSelectableTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
    @account = accounts(:depository)
  end

  test "each kind covers the dates it covers in Reports" do
    PeriodSelection::MONTHS.each_key do |type|
      get reports_path(period_type: type)
      reports = %i[@start_date @end_date].map { |name| @controller.instance_variable_get(name) }
      selection = PeriodSelection.new(type)

      assert_equal reports.first, selection.start_date, type
      assert_equal [ reports.last, Date.current ].min, selection.period.end_date, type
    end
  end

  test "the kind picked on one page opens on the others, always at the current period" do
    get account_path(@account, period_type: "quarterly", start_date: "2025-02-01")
    assert_response :success
    assert_select "[data-testid=period-nav] button", text: I18n.t("reports.index.period_label.quarterly", quarter: 1, year: 2025)

    get portfolio_path
    assert_select "[data-testid=period-nav] button",
      text: I18n.t("reports.index.period_label.quarterly", quarter: Date.current.quarter, year: Date.current.year)
  end

  test "an unknown kind and an unreadable date show the current month" do
    get account_path(@account, period_type: "fortnight", start_date: "soon")

    assert_response :success
    assert_select "[data-testid=period-nav] button", text: I18n.l(Date.current, format: :month_year)
  end

  test "the rest of the address stays when the period changes" do
    get portfolio_path(sort: "name", dir: "asc", period_type: "monthly", start_date: "2025-03-01")

    previous = css_select("[data-testid=period-nav] a").first
    assert_equal({ "sort" => "name", "dir" => "asc", "period_type" => "monthly", "start_date" => "2025-02-01" }, query_of(previous))

    get portfolio_path(sort: "name", dir: "asc", period_type: "monthly", start_date: "2025-03-01")
    kept = css_select("a[href*='portfolio_currency=']") + css_select("th a[href*='sort=']")
    assert_operator kept.size, :>, 1
    kept.each { |link| assert_equal "2025-03-01", query_of(link)["start_date"], link["href"] }
  end

  test "the picker turns to another year without the page around it" do
    get account_path(@account, period_type: "monthly", start_date: "2025-03-01", picker_date: "2024-01-01", chart_view: "balance"),
      headers: { "Turbo-Frame" => PeriodSelectable::PICKER_FRAME }

    assert_response :success
    assert_select "turbo-frame##{PeriodSelectable::PICKER_FRAME}", 1
    assert_select "#lineChart", 0
    months = css_select("a[data-turbo-frame=_top]")
    assert_equal 12, months.size
    assert_equal({ "chart_view" => "balance", "period_type" => "monthly", "start_date" => "2024-01-01" }, query_of(months.first))
    assert_select "a[aria-current]", 0
  end

  test "the picker stays closed to an account of another family" do
    other = Account.where.not(family: @user.family).first || families(:empty).accounts.create!(name: "Other", balance: 0, currency: "USD", accountable: Depository.new)

    get account_path(other, picker_date: "2024-01-01"), headers: { "Turbo-Frame" => PeriodSelectable::PICKER_FRAME }

    assert_response :not_found
  end

  test "dates picked by hand keep the activity filters" do
    get account_path(@account, period_type: "custom", start_date: "2026-01-05", end_date: "2026-02-10", q: { search: "tea & milk", categories: %w[Food Rent] })

    form = css_select("form").find { |candidate| candidate.at_css("input[type=date][name=start_date]") }
    fields = form.css("input[type=hidden]").map { |input| [ input["name"], input["value"] ] }
    assert_includes fields, [ "period_type", "custom" ]
    assert_includes fields, [ "q[search]", "tea & milk" ]
    assert_includes fields, [ "q[categories][]", "Rent" ]
  end

  test "a loan keeps the timescales of its own chart" do
    get account_path(accounts(:loan))

    assert_response :success
    assert_select "[data-testid=period-nav]", 0
    assert_select "a[href*='period=last_5_years']"
  end

  private
    def query_of(link)
      Rack::Utils.parse_nested_query(URI.parse(link["href"]).query)
    end
end
