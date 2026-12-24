require "application_system_test_case"

class PeriodPickerBackTest < ApplicationSystemTestCase
  setup do
    sign_in users(:family_admin)
    @account = accounts(:depository)
  end

  test "a period is picked by kind, by arrow and from the grid, and Back returns through them" do
    visit account_path(@account)
    assert_period l(Date.current, format: :month_year)

    pick_kind :ytd
    assert_period I18n.t("reports.index.period_label.ytd", year: Date.current.year)

    find("a[aria-label='#{I18n.t("reports.index.previous_period")}']").click
    assert_period (Date.current.year - 1).to_s
    assert_link I18n.t("reports.index.today")

    find("[data-testid=period-nav] button", text: (Date.current.year - 1).to_s).click
    find("a[aria-label='#{I18n.t("reports.index.previous_decade")}']").click
    click_link (Date.current.year / 10 * 10 - 1).to_s
    assert_period (Date.current.year / 10 * 10 - 1).to_s

    page.go_back
    assert_period (Date.current.year - 1).to_s
    page.go_back
    assert_period I18n.t("reports.index.period_label.ytd", year: Date.current.year)
    page.go_back
    assert_period l(Date.current, format: :month_year)
    assert_current_path account_path(@account)
  end

  test "Back after a tab switch and a pick shows the tab and the previous period" do
    account = accounts(:investment)
    visit account_path(account)
    find("[role='tab']", text: "Holdings").click
    assert_current_path account_path(account, tab: "holdings")

    pick_kind :last_12_months
    page.go_back

    assert_period l(Date.current, format: :month_year)
    assert_selector "[role='tab'][aria-selected='true']", text: "Holdings"
    assert_current_path account_path(account, tab: "holdings")
  end

  test "the portfolio takes dates picked by hand" do
    users(:family_admin).update!(preferences: { "preview_features_enabled" => true })
    visit portfolio_path

    pick_kind :custom
    from = 3.months.ago.to_date
    fill_in "start_date", with: from
    assert_current_path(/start_date=#{from.iso8601}/)
    assert_field "start_date", with: from.iso8601
  end

  private
    def l(...) = I18n.l(...)

    def assert_period(label)
      assert_selector "[data-testid=period-nav] button", text: /\A#{Regexp.escape(label)}\z/
    end

    def pick_kind(type)
      label = I18n.t("reports.compact.periods.#{type}")
      find("[data-testid=report-period-menu] button").click
      click_link label
      assert_selector "[data-testid=report-period-menu] button", text: label
    end
end
