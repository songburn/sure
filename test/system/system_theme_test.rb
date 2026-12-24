require "application_system_test_case"
require "support/phone_browser"

class SystemThemeTest < ApplicationSystemTestCase
  include PhoneBrowser

  setup do
    skip "needs Chrome DevTools" unless devtools?

    users(:family_admin).update!(theme: "system")
    prefer "dark"
    sign_in users(:family_admin)
  end

  teardown do
    if devtools?
      cdp "Network.setBlockedURLs", urls: []
      cdp "Emulation.setEmulatedMedia", features: []
    end
  end

  test "the page is dark before its scripts start, whatever the theme was last" do
    page.execute_script("localStorage.theme = 'light'; sessionStorage.startedAgainAt = Date.now()")
    cdp "Network.enable"
    cdp "Network.setBlockedURLs", urls: [ "*/assets/*.js" ]
    visit transactions_path

    assert_selector "html[data-theme='dark']"
    assert_nil page.evaluate_script("window.Stimulus || null")
  end

  test "the page follows a change it slept through" do
    assert_selector "html[data-theme='dark']"
    page.execute_script("document.documentElement.dataset.theme = 'light'; document.dispatchEvent(new Event('visibilitychange'))")
    assert_selector "html[data-theme='dark']"
  end

  private
    def prefer(scheme) = cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: scheme } ])
end
