require "test_helper"

class AccountsPanelsControllerTest < ActionDispatch::IntegrationTest
  IPHONE = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148".freeze

  setup do
    sign_in @user = users(:family_admin)
    @account = accounts(:depository)
  end

  test "a phone gets the accounts apart from the page, a computer within it" do
    get transactions_url, headers: phone
    assert_select "#account-sidebar-tabs", count: 0
    assert_select "turbo-frame#accounts_panel[loading=lazy][src=?]", accounts_panel_path
    assert_select "#accounts_panel [role=status][aria-label=?]", "Loading accounts"

    get transactions_url
    assert_select "#account-sidebar-tabs", count: 2
    assert_select "#accounts_panel", count: 0
  end

  test "shows the accounts" do
    get accounts_panel_url, headers: phone

    assert_response :success
    assert_select "turbo-frame#accounts_panel a[href=?]", account_path(@account)
  end

  test "marks the account whose page is open" do
    get account_url(@account), headers: phone
    source = css_select("#accounts_panel").first["src"]
    assert_includes source, @account.id

    get source, headers: phone
    assert_select "a[href=?][data-active-account]", account_path(@account)
    assert_select "a[data-active-account]:not([href='#{account_path(@account)}'])", count: 0
  end

  test "shows nobody else's accounts" do
    sign_in users(:empty)
    get accounts_panel_url(account_id: @account.id), headers: phone

    assert_select "a[href=?]", account_path(@account), count: 0
  end

  test "asks to sign in" do
    @user.sessions.destroy_all
    get accounts_panel_url
    assert_redirected_to new_session_url
  end

  private
    def phone = { "User-Agent" => IPHONE }
end
