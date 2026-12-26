require "application_system_test_case"
require "support/phone_browser"

# How the window of a new operation comes and goes, see family/DESIGN.md. What it does once it is
# there is in phone_entry_test, which runs without the movements.
class PhoneFormMotionTest < ApplicationSystemTestCase
  include PhoneBrowser

  PAGE = 844
  KEYBOARD = 330

  setup do
    skip "needs Chrome DevTools" unless devtools?

    @user = users(:family_admin)
    @user.update!(locale: "en", default_account: accounts(:depository))
    start_phone user_agent: IPHONE
    sign_in @user
    visit transactions_path
    page.execute_script("localStorage.clear()")
  end

  teardown do
    if devtools?
      cdp "Emulation.setEmulatedMedia", features: []
      stop_phone
    end
  end

  test "the window opens with the room the keyboard took the last time" do
    open_form
    assert_no_selector "dialog[data-keyboard]"
    show_keyboard PAGE - KEYBOARD
    assert_equal KEYBOARD, remembered
    close_form
    hide_keyboard

    open_form
    assert_selector "dialog[data-keyboard][data-keyboard-expected]"
    settled
    before = window_rows
    show_keyboard PAGE - KEYBOARD
    assert_no_selector "dialog[data-keyboard-expected]"
    assert_equal before, window_rows
  end

  test "a keyboard of another height moves the window smoothly and is remembered instead" do
    remember 280
    open_form
    settled
    assert_smooth_keyboard PAGE - KEYBOARD
    assert_equal KEYBOARD, remembered
  end

  test "the room is given back when no keyboard comes" do
    remember KEYBOARD
    open_form
    assert_selector "dialog[data-keyboard]"
    assert_no_selector "dialog[data-keyboard]"
    assert_nil remembered
  end

  test "the keyboard of another field is not the one to remember" do
    open_form
    find("#phone_entry_name").click
    show_keyboard PAGE - KEYBOARD
    assert_nil remembered
  end

  test "a recorded operation opens at its full height" do
    remember KEYBOARD
    entry = accounts(:depository).entries.create!(name: "Lunch", date: Date.current, amount: 5, currency: "USD", entryable: Transaction.new)
    visit transactions_path
    click_on entry.name
    assert_field "entry[name]", with: "Lunch"
    assert_no_selector "dialog[data-keyboard]"
  end

  test "the button shrinks to nothing as the finger lets go, and comes back if that was no tap" do
    slow_down
    release_button
    assert_equal "0", button_scales.last
    assert_operator button_scales.second.to_f, :>, 1

    assert_eventually { button_scales.blank? }
    assert_no_selector "dialog[open]"
  end

  test "the fields appear from top to bottom, and the button is back behind them" do
    slow_down
    release_button
    open_form

    rows = appearing
    assert_operator rows.size, :>=, 5
    assert_equal rows.map { |row| row["top"] }.sort, rows.map { |row| row["top"] }
    assert_equal rows.each_index.map { |index| [ index * 80, 480 ].min }, rows.map { |row| row["delay"] }
    assert_equal [ 320 ], rows.map { |row| row["duration"] }.uniq
    assert_eventually { button_scales.blank? }
    assert_eventually { appearing.all? { |row| row["state"] == "running" } }
  end

  test "the window slides off the screen, whatever room the keyboard left it" do
    open_form
    show_keyboard PAGE - KEYBOARD
    settled
    slow_down
    within("dialog[open]") { click_on "Close" }

    assert_selector "dialog[data-closing]"
    assert_eventually { sliding.present? }
    way = find("dialog[open] [data-ds--dialog-target=content]").evaluate_script("document.documentElement.clientHeight - this.offsetTop")
    assert_operator sliding[/[\d.]+/].to_f, :>=, way - 1
    assert_equal false, page.evaluate_script("document.activeElement.matches('input')")

    cdp "Animation.setPlaybackRate", playbackRate: 1
    assert_no_selector "dialog"
  end

  test "nothing moves for those who asked for less motion" do
    cdp "Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ]
    slow_down
    release_button
    assert_empty button_scales
    open_form
    assert_empty appearing
    close_form
  end

  private
    def open_form
      find("[data-testid='phone-entry']").evaluate_script("this.click()")
      assert_selector "dialog[open]"
    end

    def close_form
      within("dialog[open]") { click_on "Close" }
      assert_no_selector "dialog"
    end

    def release_button
      find("[data-testid='phone-entry']").execute_script(<<~JS)
        const { x, y, width, height } = this.getBoundingClientRect();
        this.dispatchEvent(new PointerEvent("pointerup", { bubbles: true, clientX: x + width / 2, clientY: y + height / 2 }));
      JS
    end

    def hide_keyboard
      page.execute_script("delete window.visualViewport.height; delete window.innerHeight; window.visualViewport.dispatchEvent(new Event('resize'))")
    end

    def remember(height) = page.execute_script("localStorage.setItem('phoneKeyboard', JSON.stringify({ 390: #{height} }))")

    def remembered = page.evaluate_script("JSON.parse(localStorage.getItem('phoneKeyboard') ?? '{}')[390]")

    # Long enough for a test to see a movement on its way.
    def slow_down
      cdp "Animation.enable"
      cdp "Animation.setPlaybackRate", playbackRate: 0.02
    end

    def button_scales
      page.evaluate_script(<<~JS)
        document.querySelector("[data-testid='phone-entry']").getAnimations()
          .filter((animation) => !animation.transitionProperty)
          .flatMap((animation) => animation.effect.getKeyframes().map((frame) => frame.scale))
      JS
    end

    def appearing
      page.evaluate_script(<<~JS)
        [...document.querySelectorAll("dialog[open] *")].flatMap((row) =>
          row.getAnimations()
            .filter((animation) => !animation.transitionProperty && animation.effect.getKeyframes?.()[0].opacity === "0")
            .map((animation) => ({ top: row.getBoundingClientRect().top, state: animation.playState, ...animation.effect.getTiming() })))
      JS
    end

    def sliding
      page.evaluate_script(<<~JS)
        document.querySelector("dialog[open] [data-ds--dialog-target=content]")?.getAnimations()
          .filter((animation) => !animation.transitionProperty)
          .map((animation) => animation.effect.getKeyframes().at(-1).transform)[0]
      JS
    end
end
