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

  # Safari gives the tap to what is under the finger by then: an operation of the list, before.
  test "a tap that comes when the button is gone still opens the window" do
    slow_down
    release_button
    under_finger = page.evaluate_script(<<~JS)
      (() => {
        const button = document.querySelector("[data-testid='phone-entry']");
        const { x, y, width, height } = button.getBoundingClientRect();
        for (const animation of button.getAnimations()) {
          animation.pause();
          animation.currentTime = animation.effect.getComputedTiming().endTime;
        }
        const found = document.elementFromPoint(x + width * 0.8, y + height * 0.3);
        found.click();
        return [button.getBoundingClientRect().width, found.dataset.testid];
      })()
    JS

    assert_equal [ 0, "phone-entry-tap-area" ], under_finger
    assert_selector "dialog[open][data-phone-entry-fresh-value='true']"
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

  test "the fields go from the bottom up, faster than they came, and the page and its button are back" do
    open_form
    settled
    slow_down
    within("dialog[open]") { click_on "Close" }

    assert_eventually { leaving.present? }
    rows = leaving
    assert_operator rows.size, :>=, 5
    assert_equal rows.map { |row| row["top"] }.sort, rows.map { |row| row["top"] }
    assert_equal rows.each_index.map { |index| [ index * 20, 120 ].min }.reverse, rows.map { |row| row["delay"] }
    assert_equal [ 160 ], rows.map { |row| row["duration"] }.uniq
    assert_equal [ "0", "1.12", "1" ], button_scales
    assert_equal 0.35, page.evaluate_script("Number(getComputedStyle(document.getElementById('main')).opacity)").round(2)

    normal_speed
    assert_no_selector "dialog"
    assert_eventually { button_scales.blank? }
  end

  test "the plate slides from one type to the other, and the tiles of that type appear" do
    open_form
    settled
    slow_down
    expense, income = %w[Expense Income].map { |type| left_of(type) }
    click_type "Income"

    assert_selector ".segmented-control__segment--active", text: "Income"
    assert_in_delta expense - income, plate["way"], 1
    assert_equal [ "inflow" ], appearing.map { |row| row["nature"] }
    normal_speed
    assert_no_selector "[data-plate]", visible: :all
  end

  test "the type changes over an open keyboard too, however quickly it is changed back" do
    open_form
    show_keyboard PAGE - KEYBOARD
    settled
    click_type "Income"
    click_type "Expense"

    assert_no_selector "[data-plate]", visible: :all
    assert_equal "outflow", find("dialog[open] [data-phone-entry-target='nature']", visible: :all).value
    assert_selector "[data-phone-entry-target='tiles'][data-nature='outflow']"
    assert_no_selector "[data-phone-entry-target='tiles'][data-nature='inflow']"
  end

  test "the plate leaves for a transfer on the tap, and what a transfer has not pales until it comes" do
    open_form
    show_keyboard PAGE - KEYBOARD
    settled
    before = shared_rows
    hold_requests
    click_type "Transfer"
    assert_selector ".segmented-control__segment--active", text: "Transfer"
    assert_eventually { opacity_of("[data-phone-entry-target=tiles]:not(.hidden)") == 0.35 }
    assert_equal 1, opacity_of("[data-controller~='money-field']")

    slow_down
    release_requests
    assert_selector "#phone_transfer_form"
    assert_equal before, shared_rows
    assert_equal 1, appearing.size

    normal_speed
    assert_eventually { page.evaluate_script("document.activeElement.matches('[data-phone-entry-target=amount]')") }
  end

  test "a transfer that does not come takes everything back" do
    open_form
    settled
    offline
    click_type "Transfer"

    assert_selector ".segmented-control__segment--active", text: "Expense"
    assert_eventually { opacity_of("[data-phone-entry-target=tiles]:not(.hidden)") == 1 }
    assert_selector "#phone_entry_form"
  end

  test "the window of a saved transfer goes before the page comes anew" do
    open_form
    click_type "Transfer"
    assert_selector "#phone_transfer_form"
    page.execute_script(<<~JS)
      window.seen = [];
      document.addEventListener("turbo:submit-end", () => window.seen.push(document.querySelector("dialog[data-closing]") ? "going" : "still there"));
      document.addEventListener("turbo:visit", () => window.seen.push(document.querySelector("dialog[open]") ? "a window" : "none"));
    JS
    find("[data-phone-entry-target='amount']").set("500")
    find("#to_account_id_trigger").click
    find("[role='option'][data-value='#{accounts(:credit_card).id}']").click
    slow_down 0.2
    click_button "Add"

    assert_text "Transfer created"
    assert_no_selector "dialog"
    assert_equal [ "going", "none" ], page.evaluate_script("window.seen").uniq
  end

  test "the window of a recorded operation slides off the screen, whatever room the keyboard left it" do
    entry = accounts(:depository).entries.create!(name: "Lunch", date: Date.current, amount: 5, currency: "USD", entryable: Transaction.new)
    visit transactions_path
    click_on entry.name
    assert_field "entry[name]", with: "Lunch"
    show_keyboard PAGE - KEYBOARD
    settled
    slow_down
    within("dialog[open]") { click_on "Close" }

    assert_selector "dialog[data-closing]"
    assert_eventually { sliding.present? }
    way = find("dialog[open] [data-ds--dialog-target=content]").evaluate_script("document.documentElement.clientHeight - this.offsetTop")
    assert_operator sliding[/[\d.]+/].to_f, :>=, way - 1
    assert_equal false, page.evaluate_script("document.activeElement.matches('input')")

    normal_speed
    assert_no_selector "dialog"
  end

  test "what is under the fields of a recorded operation moves with them when the type changes" do
    # Two rows of tiles for an expense, one for an income.
    entries = %w[Food Home Shoes Sport Books].map do |name|
      category = @user.family.categories.create!(name: "#{name} tile", color: "#2563eb", lucide_icon: "shapes")
      accounts(:depository).entries.create!(name: name, date: Date.current, amount: 5, currency: "USD", entryable: Transaction.new(category: category))
    end
    visit transactions_path
    click_on entries.first.name
    assert_field "entry[name]", with: entries.first.name
    settled
    more = "document.querySelector('dialog[open] details:not(details details)')"
    before = page.evaluate_script("#{more}.getBoundingClientRect().top")
    slow_down
    click_type "Income"

    assert_eventually { page.evaluate_script("#{more}.getAnimations().some((animation) => !animation.transitionProperty)") }
    assert_in_delta before, page.evaluate_script("#{more}.getBoundingClientRect().top"), 3
    normal_speed
    assert_eventually { page.evaluate_script("#{more}.getBoundingClientRect().top") < before - 20 }
  end

  test "nothing moves for those who asked for less motion" do
    cdp "Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ]
    slow_down
    release_button
    assert_empty button_scales
    open_form
    assert_empty appearing
    click_type "Income"
    assert_no_selector "[data-plate]", visible: :all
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
    def slow_down(rate = 0.02)
      cdp "Animation.enable"
      cdp "Animation.setPlaybackRate", playbackRate: rate
    end

    def normal_speed = cdp("Animation.setPlaybackRate", playbackRate: 1)

    def click_type(type) = find("dialog[open] .segmented-control__segment", text: type).click

    def left_of(type) = find("dialog[open] .segmented-control__segment", text: type).evaluate_script("this.getBoundingClientRect().left")

    def opacity_of(part) = find("dialog[open] #{part}", match: :first).evaluate_script("Number(getComputedStyle(this.closest('dialog *')).opacity)").round(2)

    # What every type has in the same place: the types, the amount and the button.
    def shared_rows
      [ ".segmented-control", "[data-controller~='money-field']", "button[form]" ].map do |part|
        find("dialog[open] #{part}", match: :first).evaluate_script("(({ top, height }) => [top, height].map(Math.round))(this.getBoundingClientRect())")
      end
    end

    # How far from its place the plate under the chosen type starts.
    def plate
      page.evaluate_script(<<~JS)
        (([animation]) => ({ way: new DOMMatrix(animation.effect.getKeyframes()[0].transform).m41 }))(document.querySelector("[data-plate]").getAnimations())
      JS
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
            .map((animation) => ({ top: row.getBoundingClientRect().top, nature: row.dataset.nature, state: animation.playState, ...animation.effect.getTiming() })))
      JS
    end

    # From top to bottom.
    def leaving
      page.evaluate_script(<<~JS)
        [...document.querySelectorAll("dialog[data-closing] *")].flatMap((row) =>
          row.getAnimations()
            .filter((animation) => !animation.transitionProperty && animation.effect.getKeyframes().at(-1).transform?.startsWith("translateY(12px"))
            .map((animation) => ({ top: row.offsetTop, ...animation.effect.getTiming() })))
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
