require "application_system_test_case"
require "support/phone_browser"

class PageMotionTest < ApplicationSystemTestCase
  include PhoneBrowser

  setup do
    skip "needs Chrome DevTools" unless devtools?

    @user = users(:family_admin)
    @user.update!(locale: "en")
    start_phone
    sign_in @user
    visit transactions_path
    assert_selector "h1", text: "Transactions"
    slow_down
  end

  teardown do
    stop_phone if devtools?
  end

  test "the marks slide to the tapped tab before its page arrives" do
    hold_requests
    tap_tab "Reports"

    assert_equal [ "Reports" ] * 2, sliding_marks

    release_requests
    assert_current_path reports_path
    assert_selector "h1", text: "Reports"
    assert_equal [ "Reports" ] * 2, sliding_marks
  end

  test "the page dims while the next one is awaited, and that one fades in" do
    hold_requests
    tap_tab "Reports"
    assert_equal [ [ "1", "0.35" ] ], fades

    release_requests
    assert_selector "h1", text: "Reports"
    assert_equal [ [ "0", "1" ] ], fades
  end

  test "a page seen before fades in once" do
    tap_tab "Reports"
    assert_selector "h1", text: "Reports"
    tap_tab "Transactions"
    assert_selector "h1", text: "Transactions"
    page.execute_script(<<~JS)
      window.starts = [];
      const animate = Element.prototype.animate;
      Element.prototype.animate = function (...args) {
        const animation = animate.apply(this, args);
        if (this.id === "main") setTimeout(() => window.starts.push([args[0][0].opacity, animation.currentTime]));
        return animation;
      };
    JS
    tap_tab "Reports"
    assert_selector "h1", text: "Reports"
    assert_no_selector "html[data-turbo-preview], html[aria-busy]"

    fresh = page.evaluate_script("window.starts").select { |opacity, at| opacity.zero? && at.to_f < 1 }
    assert_equal 1, fresh.size
  end

  test "a refresh of the same page moves nothing" do
    page.execute_script("window.refreshed = false; document.addEventListener('turbo:render', () => { window.refreshed = true })")
    page.execute_script("Turbo.session.refresh(location.href)")

    assert_eventually { page.evaluate_script("window.refreshed") }
    assert_empty fades
    assert_empty sliding_marks
  end

  test "nothing moves for those who asked for less motion" do
    cdp "Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ]
    hold_requests
    tap_tab "Reports"
    assert_empty fades
    assert_empty sliding_marks

    release_requests
    assert_selector "h1", text: "Reports"
    assert_empty fades
  ensure
    cdp "Emulation.setEmulatedMedia", features: []
  end

  private
    def tap_tab(name) = find("nav[data-viewport-target='bottomNav']").click_on(name)

    # Long enough for a test to see a movement on its way.
    def slow_down
      cdp "Animation.enable"
      cdp "Animation.setPlaybackRate", playbackRate: 0.02
    end

    def sliding_marks
      page.evaluate_script(<<~JS)
        [...document.querySelectorAll("[data-nav-mark]")]
          .filter((mark) => mark.getAnimations().length > 0)
          .map((mark) => mark.closest("[data-nav-item]").textContent.trim())
      JS
    end

    def fades
      page.evaluate_script(<<~JS)
        document.getElementById("main").getAnimations()
          .map((animation) => animation.effect.getKeyframes().map((frame) => frame.opacity))
      JS
    end
end
