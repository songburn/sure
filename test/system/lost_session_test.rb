require "application_system_test_case"
require "support/phone_browser"

# iOS can drop the session cookie of a home-screen app and keep the sign-in.
class LostSessionTest < ApplicationSystemTestCase
  include PhoneBrowser

  setup do
    skip "needs Chrome DevTools" unless devtools?

    sign_in users(:family_admin)
    # Answers to what the page still asks for would bring the cookie back.
    visit "/404.html"
    assert_eventually do
      page.driver.browser.manage.delete_cookie("_sure_session")
      sleep 1
      cookie_names.exclude?("_sure_session")
    end
    cdp "Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: "dark" } ]
  end

  teardown do
    cdp "Emulation.setEmulatedMedia", features: [] if devtools?
  end

  test "the app opened without a session starts its scripts and takes the theme of the phone" do
    assert_includes cookie_names, "session_token"
    visit root_path

    assert_selector "html[data-theme=dark] [data-testid=transactions-period]"
    assert_eventually { page.evaluate_script("!!window.Turbo") }
  end

  private
    def cookie_names = page.driver.browser.manage.all_cookies.map { |cookie| cookie[:name] }
end
