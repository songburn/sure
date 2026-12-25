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

  test "the page dims while the next one is awaited, and its tiles appear from top to bottom" do
    hold_requests
    tap_tab "Reports"
    assert_equal [ [ "1", "0.35" ] ], fades

    release_requests
    assert_selector "h1", text: "Reports"
    assert_empty fades

    tiles = appearing
    assert_operator tiles.size, :>=, 3
    assert_includes tiles.first["text"], "Reports"
    assert_equal tiles.map { |tile| tile["top"] }.sort, tiles.map { |tile| tile["top"] }
    assert_equal tiles.each_index.map { |index| [ index * 80, 480 ].min }, tiles.map { |tile| tile["delay"] }
  end

  test "the floating button appears where it stays" do
    start_phone user_agent: IPHONE
    visit transactions_path
    slow_down
    place = -> { find("#main a.fixed", visible: :all).evaluate_script("this.getBoundingClientRect().toJSON()") }
    before = place.call

    tap_tab "Reports"
    assert_selector "h1", text: "Reports"
    tap_tab "Transactions"
    assert_selector "h1", text: "Transactions"
    assert_not_empty appearing
    assert_equal before, place.call
  end

  test "the tiles of a page seen before appear once" do
    tap_tab "Reports"
    assert_selector "h1", text: "Reports"
    tap_tab "Transactions"
    assert_selector "h1", text: "Transactions"
    page.execute_script(<<~JS)
      window.starts = [];
      const animate = Element.prototype.animate;
      Element.prototype.animate = function (...args) {
        const animation = animate.apply(this, args);
        if (args[0][0].opacity === 0 && args[1].delay === 0) setTimeout(() => window.starts.push(animation.currentTime));
        return animation;
      };
    JS
    tap_tab "Reports"
    assert_selector "h1", text: "Reports"
    assert_no_selector "html[data-turbo-preview], html[aria-busy]"

    assert_equal 1, page.evaluate_script("window.starts").count { |at| at.to_f < 1 }
  end

  test "a refresh of the same page moves nothing" do
    page.execute_script("window.refreshed = false; document.addEventListener('turbo:render', () => { window.refreshed = true })")
    page.execute_script("Turbo.session.refresh(location.href)")

    assert_eventually { page.evaluate_script("window.refreshed") }
    assert_empty fades
    assert_empty appearing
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
    assert_empty appearing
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

    def appearing
      page.evaluate_script(<<~JS)
        [...document.querySelectorAll("#main *")].flatMap((tile) =>
          tile.getAnimations()
            .filter((animation) => animation.effect.getKeyframes?.()[0].opacity === "0")
            .map((animation) => ({
              text: tile.textContent, top: tile.getBoundingClientRect().top, delay: animation.effect.getTiming().delay,
            })))
      JS
    end

    def fades
      page.evaluate_script(<<~JS)
        document.getElementById("main").getAnimations()
          .map((animation) => animation.effect.getKeyframes().map((frame) => frame.opacity))
      JS
    end
end
