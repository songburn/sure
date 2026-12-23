require "test_helper"

# The portfolio on a phone: opened from Reports, a line per position instead of the wide table.
class PortfolioOnPhoneTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    use_preview(true)
    sign_in @user
  end

  test "reports lead to the portfolio" do
    get reports_url
    assert_select "header a[href=?]", portfolio_path

    use_preview(false)
    get reports_url
    assert_select "header a[href=?]", portfolio_path, count: 0
  end

  test "every position has a line that opens it" do
    get portfolio_url

    assert_response :success
    positions = @user.family.investment_statement(user: @user).current_holdings
    assert positions.any?
    positions.each do |holding|
      assert_select "ul a[href='#{holding_path(holding)}'][data-turbo-frame=drawer]", count: 1 do
        assert_select "p", text: ApplicationController.helpers.format_money(holding.amount_money)
      end
    end
  end

  private
    def use_preview(on)
      @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => on))
    end
end
