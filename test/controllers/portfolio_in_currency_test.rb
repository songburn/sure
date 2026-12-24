require "test_helper"

# The currency picked for investments, on the Portfolio page and on an account's chart.
class PortfolioInCurrencyTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
    sign_in @user
    @account = accounts(:investment)
    # A rate old enough to stand for the whole history.
    [ 3.years.ago.to_date, Date.current ].each { |date| ExchangeRate.create!(from_currency: "USD", to_currency: "EUR", date: date, rate: 0.5) }
  end

  test "a pick changes the whole portfolio and is remembered" do
    value = @user.family.investment_statement(user: @user).portfolio_value_money

    get portfolio_url(portfolio_currency: "EUR")
    assert_response :success
    get portfolio_url

    assert_select "[data-testid=summary-figure] p", text: Money.new(value.amount / 2, "EUR").format(precision: 0)
    assert_select "#portfolio-accounts a", text: /#{Regexp.escape(ApplicationController.helpers.format_money(Money.new(@account.balance / 2, "EUR")))}/
    assert_select "#portfolio-holdings td", text: /\$/, count: 0
  end

  test "an account's chart follows the pick and keeps the account's own amount beside it" do
    get account_url(@account, portfolio_currency: "EUR")

    assert_response :success
    assert_select "##{dom_id(@account, :chart)}" do
      assert_select "p.text-3xl", text: Money.new(@account.balance / 2, "EUR").format
      assert_select "p.text-secondary", text: @account.balance_money.format
    end
  end

  test "gains stay in the account's currency, and other accounts have no choice" do
    get account_url(@account, portfolio_currency: "EUR")
    get account_url(@account, chart_view: "gains")
    assert_select "a[href*=portfolio_currency]", count: 0

    get account_url(accounts(:depository))
    assert_select "a[href*=portfolio_currency]", count: 0
    assert_select "p.text-3xl", text: accounts(:depository).balance_money.format
  end

  test "reports keep the family's currency" do
    get portfolio_url(portfolio_currency: "EUR")
    get reports_url

    assert_response :success
    assert_no_match(/€/, css_select("main").text)
  end

  private
    def dom_id(...) = ActionView::RecordIdentifier.dom_id(...)
end
