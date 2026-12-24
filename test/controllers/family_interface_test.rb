require "test_helper"

# What the fork hides or translates for our family (family/PLAN.md, feature 1).
class FamilyInterfaceTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
  end

  test "the menus have no budgets or goals" do
    get transactions_url

    assert_response :success
    assert_select "nav a[href=?]", transactions_path
    [ budgets_path, plan_path, goals_path ].each { |path| assert_select "nav a[href=?]", path, count: 0 }
  end

  # A phone has only the bar at the bottom, so everything has to be in it.
  test "the bottom bar leads to the operations first and has the portfolio, home is gone" do
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => true))

    get reports_url

    links = css_select("nav[data-viewport-target=bottomNav] a").pluck("href")
    assert_equal [ transactions_path, bills_path, reports_path, portfolio_path ], links - [ chats_path ]
    assert_equal [ transactions_path, bills_path, reports_path, portfolio_path ], css_select("ul li a").pluck("href") & links
    assert_select "nav a[href=?]", root_path, count: 0
  end

  test "breadcrumbs do not begin with a home that is not there" do
    get reports_url

    assert_select "[data-breadcrumbs] a[href=?]", root_path, count: 0
    assert_select "[data-breadcrumbs]", text: /#{I18n.t("breadcrumbs.reports")}/
  end

  test "the page does not ask for the status bar that iOS blurs" do
    get transactions_url

    assert_response :success
    assert_select "meta[name=?]", "apple-mobile-web-app-capable"
    assert_select "meta[name=?]", "apple-mobile-web-app-status-bar-style", count: 0
  end

  test "the reports page shows no budget card while no budget is set up" do
    @user.family.budgets.destroy_all

    get reports_url(period_type: :monthly)

    assert_response :success
    assert_select "h3", text: I18n.t("reports.summary.total_income")
    assert_select "h3", text: I18n.t("reports.summary.budget_performance"), count: 0
  end

  # Upstream translations load after ours and win, so ours may only fill gaps.
  test "our Russian strings use the same placeholders as the English ones" do
    ours = leaves(YAML.load_file(Rails.root.join("config/locales/family/ru.yml")).fetch("ru"))

    assert_not_empty ours
    ours.each do |key, value|
      english = I18n.t(key.sub(/\.(one|few|many|other)\z/, ""), locale: :en, default: nil)
      english = english[:other] if english.is_a?(Hash)
      allowed = english.to_s.scan(/%\{\w+\}/) + [ "%{count}" ]

      assert_empty value.to_s.scan(/%\{\w+\}/) - allowed, "unknown placeholder in #{key}"
    end
  end

  private
    def leaves(node, path = nil)
      node.flat_map do |key, value|
        full = [ path, key ].compact.join(".")
        value.is_a?(Hash) ? leaves(value, full).to_a : [ [ full, value ] ]
      end.to_h
    end
end
