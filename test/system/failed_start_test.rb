require "application_system_test_case"
require "support/phone_browser"

class FailedStartTest < ApplicationSystemTestCase
  include PhoneBrowser

  setup do
    skip "needs Chrome DevTools" unless devtools?

    sign_in users(:family_admin)
    cdp "Network.enable"
  end

  teardown do
    cdp "Network.setBlockedURLs", urls: [] if devtools?
  end

  { "styles" => "*/assets/tailwind*", "scripts" => "*/assets/application-*.js" }.each do |name, files|
    test "a page without its #{name} loads itself again, but not for ever" do
      cdp "Network.setBlockedURLs", urls: [ files ]
      visit transactions_path

      assert_eventually { loaded_as == "reload" }
      started = page.evaluate_script("performance.timeOrigin")
      sleep 1
      assert_equal started, page.evaluate_script("performance.timeOrigin")
    end
  end

  test "a page that starts well is left alone" do
    visit transactions_path
    assert_selector "[data-testid=transactions-period]"
    assert_equal "navigate", loaded_as
  end

  private
    def loaded_as = page.evaluate_script("performance.getEntriesByType('navigation')[0].type")
end
