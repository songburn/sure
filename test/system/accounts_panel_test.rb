require "application_system_test_case"
require "support/phone_browser"

class AccountsPanelTest < ApplicationSystemTestCase
  include PhoneBrowser

  setup do
    skip "needs Chrome DevTools" unless devtools?

    @user = users(:family_admin)
    @user.update!(locale: "en")
    @account = accounts(:depository)
    start_phone user_agent: IPHONE
    sign_in @user
    # The browser keeps 250 requests, and the scripts of a page alone are about as many.
    @script = cdp("Page.addScriptToEvaluateOnNewDocument", source: "performance.setResourceTimingBufferSize(1000)")["identifier"]
    visit transactions_path
  end

  teardown do
    if devtools?
      cdp "Page.removeScriptToEvaluateOnNewDocument", identifier: @script
      stop_phone
    end
  end

  test "the accounts load when the panel is opened" do
    assert_equal 0, panel_requests
    open_panel
    within("#accounts_panel") do
      click_on "All"
      find("summary", text: "Cash").click
      assert_text @account.name
    end
    assert_equal 1, panel_requests

    within("#accounts_panel") { first("a[href='#{account_path(@account)}']", visible: true).click }
    assert_current_path account_path(@account), ignore_query: true
  end

  test "after a lost connection the panel loads on opening again" do
    offline
    open_panel
    assert_text "Couldn't open it"
    page.execute_script("document.querySelector('[data-app-layout-target=mobileSidebar]').classList.add('hidden')")
    online
    open_panel
    assert_selector "#accounts_panel #account-sidebar-tabs"
  end

  private
    def open_panel = page.execute_script("document.querySelector(\"[data-action='app-layout#openMobileSidebar']\").click()")

    def panel_requests = page.evaluate_script("performance.getEntriesByType('resource').filter((e) => e.name.includes('/accounts_panel')).length")
end
