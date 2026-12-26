require "application_system_test_case"
require "support/phone_browser"

# The window of a recorded operation on a phone looks like the form of a new one, but every field saves itself.
class RecordedEntryOnPhoneTest < ApplicationSystemTestCase
  include PhoneBrowser

  WINDOW = "turbo-frame#drawer dialog[open]".freeze

  setup do
    skip "needs Chrome DevTools" unless devtools?

    @user = users(:family_admin)
    @account = accounts(:depository)
    @user.update!(locale: "en", default_account: @account)
    # The tiles are the categories used most, so only these operations count.
    Entry.delete_all
    @cafe, @bus, @rare = { "Cafe" => "coffee", "Bus" => "bus", "Rare" => "shapes" }.map do |name, icon|
      @user.family.categories.create!(name: name, color: "#ea580c", lucide_icon: icon)
    end
    @pay = @user.family.categories.create!(name: "Pay", color: "#4da568", lucide_icon: "circle-dollar-sign")
    @entry = add "Corner", 5, @cafe
    add "Ticket", 3, @bus
    add "June", -100, @pay
    %w[Food Home Shoes Sport Books].each do |name|
      2.times { add name, 4, @user.family.categories.find_or_create_by!(name: name, color: "#2563eb", lucide_icon: "shapes") }
    end

    start_phone user_agent: IPHONE
    cdp "Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ]
    sign_in @user
    visit transactions_path
  end

  teardown do
    if devtools?
      cdp "Emulation.setEmulatedMedia", features: []
      stop_phone
    end
  end

  test "a tap on a category saves it, a second tap keeps it" do
    open_entry
    assert_selector "button[aria-pressed='true']", text: "Cafe"
    within(WINDOW) { click_on "Bus" }
    assert_eventually { category == @bus }

    within(WINDOW) { click_on "Bus" }
    assert_selector "button[aria-pressed='true']", text: "Bus"
    settle
    assert_equal @bus, category
  end

  test "a shop is remembered in silence, and the question waits for the window to close" do
    open_entry
    within(WINDOW) { click_on "Bus" }
    assert_eventually { shop_category == @bus.id }
    find(WINDOW).send_keys :escape
    assert_no_selector WINDOW
    assert_no_selector "#cta *", visible: :all

    # The rule has filled a payment by now, and that one would change too.
    add "Corner", 6, @bus
    open_entry visit_window: true
    pick_from_all "Cafe"
    assert_eventually { category == @cafe }
    find(WINDOW).send_keys :escape
    within("#cta") { click_on "All new ones" }

    assert_no_selector "#cta *", visible: :all
    assert_eventually { shop_category == @cafe.id }
  end

  test "a category from the screen of all of them is saved, and so is none" do
    open_entry
    pick_from_all "Rare"
    assert_eventually { category == @rare }
    assert_selector "button[aria-pressed='true']", text: "Rare"

    pick_from_all "Uncategorized"
    assert_eventually { category.nil? }
    within WINDOW do
      assert_no_selector "[data-phone-entry-target='tile'][aria-pressed='true']"
      assert_no_selector "[data-phone-entry-target='spareTile']"
    end
  end

  test "the type is changed by hand only" do
    open_entry
    pick_from_all "Pay"
    assert_eventually { category == @pay }
    assert_equal 5, @entry.reload.amount
    assert_selector "#{WINDOW} [aria-current='true']", text: "Expense"

    within(WINDOW) { click_on "Income" }
    assert_eventually { @entry.reload.amount == -5 }
    assert_equal @pay, category
    assert_selector "##{dom_id(@entry)}", text: "$5.00", visible: :all
  end

  test "the amount, the name and the day are saved" do
    open_entry
    within WINDOW do
      find("#entry_amount").set("7.25")
      find("#phone_entry_name").set("Bakery").send_keys(:enter)
      click_on "Yesterday"
    end
    assert_eventually { [ @entry.reload.amount, @entry.name, @entry.date ] == [ 7.25, "Bakery", Date.yesterday ] }
    assert_selector WINDOW
    assert_equal @cafe, category
  end

  test "the currency is chosen on the same screen as in a new operation, and saved" do
    open_entry
    within WINDOW do
      click_on "USD"
      assert_selector "h3", text: "Currency"
      fill_in "Search currencies", with: "zlot"
      click_on "PLN"
      assert_no_selector "h3", text: "Currency"
      assert_button "PLN"
      assert_selector "[data-money-field-target='symbol']", text: "zł"
    end
    assert_eventually { @entry.reload.currency == "PLN" }
    assert_equal 5, @entry.amount
  end

  test "a rate goes with the currency and the day it was given for" do
    ExchangeRate.create!(from_currency: "PLN", to_currency: "USD", date: Date.current, rate: 0.27)
    open_entry
    pick_currency "PLN"
    assert_field "Exchange rate", with: "0.27"
    assert_eventually { rate == 0.27 }

    find_field("Exchange rate").set("0.3").send_keys(:tab)
    assert_eventually { rate == 0.3 }
    visit transactions_path
    open_entry
    assert_field "Exchange rate", with: "0.30"
    settle
    assert_equal 0.3, rate

    pick_currency "USD"
    assert_no_field "Exchange rate"
    assert_eventually { rate.nil? && @entry.reload.currency == "USD" }
  end

  test "a rate of the market is only shown until something changes" do
    ExchangeRate.create!(from_currency: "PLN", to_currency: "USD", date: Date.current, rate: 0.27)
    @entry.update!(currency: "PLN")
    open_entry
    assert_field "Exchange rate", with: "0.27"
    settle
    assert_nil rate
  end

  test "a past name is offered and saved, and leaves the category alone" do
    add "Corner bakery", 4, @bus
    open_entry
    within WINDOW do
      find("#phone_entry_name").set("baker")
      click_on "Corner bakery"
      assert_field "phone_entry_name", with: "Corner bakery"
    end
    assert_eventually { @entry.reload.name == "Corner bakery" }
    settle
    assert_equal [ "Corner bakery", @cafe ], [ @entry.reload.name, category ]
  end

  test "Done saves the field that is still being typed in" do
    open_entry
    find("#phone_entry_name").set("Bakery")
    # A tap on an iPhone's button, unlike a click here, does not take the focus from the field.
    find(WINDOW).find("button", text: "Done").evaluate_script("this.click()")
    assert_no_selector WINDOW
    assert_eventually { @entry.reload.name == "Bakery" }
  end

  test "a field saved leaves alone what a rule has changed meanwhile" do
    open_entry
    @entry.transaction.update!(category: @bus)
    within(WINDOW) { click_on "Yesterday" }
    assert_eventually { @entry.reload.date == Date.yesterday }
    assert_equal @bus, category
  end

  test "a day of another year is shown with its year" do
    @entry.update!(date: Date.new(2.years.ago.year, 3, 4))
    open_entry visit_window: true
    assert_selector "#{WINDOW} [data-phone-entry-target='otherDay'][aria-pressed='true']", text: "Mar 4, #{2.years.ago.year}"
  end

  test "a part of a split keeps its amount, type and day, but takes a category" do
    @entry.split!([ { name: "Part", amount: 5, category_id: @cafe.id } ])
    @entry = @entry.child_entries.sole
    open_entry visit_window: true

    within WINDOW do
      assert_selector "#entry_amount:disabled"
      assert_selector "button:disabled", text: "Income"
      assert_selector "button:disabled", text: "Yesterday"
      assert_no_button "Delete"
      click_on "Bus"
    end
    assert_eventually { category == @bus }
  end

  test "the window opened by the tap has everything where it is going to be" do
    @entry.update!(notes: "Paid by phone, and a long story of how it came to that, told in several lines")
    @entry.transaction.update!(tags: [ tags(:one) ])
    add "Card", 6, @bus
    Entry.find_by!(name: "Card").update!(external_id: "bank-1", source: "bank")
    visit transactions_path

    { @entry.name => "Expense", "June" => "Income", "Ticket" => "Expense", "Card" => "Expense" }.each do |name, type|
      hold_requests
      click_on name
      assert_selector "#{WINDOW}[data-opening] .segmented-control__segment--active", text: type
      before = boxes
      assert_operator before.size, :>, 10
      release_requests
      assert_selector "#{WINDOW} [data-phone-entry-target='tile']"
      assert_equal before, boxes, name
      within(WINDOW) { click_on "Done" }
      assert_no_selector WINDOW
    end
  end

  test "the window makes room for the keyboard smoothly" do
    cdp "Emulation.setEmulatedMedia", features: []
    [ @entry.name, "June" ].each do |name|
      click_on name
      assert_selector "#{WINDOW} [data-phone-entry-target='tile']"
      settled
      assert_smooth_keyboard 450
      visit transactions_path
    end
  end

  test "with the keyboard open the day is above the buttons, and More waits, as in a new operation" do
    open_entry
    within(WINDOW) { assert_selector "summary", text: "MORE" }
    show_keyboard 415
    within WINDOW do
      assert_no_selector "summary", text: "MORE"
      day = find_button("Yesterday").evaluate_script("this.getBoundingClientRect().bottom")
      done = find_button("Done").evaluate_script("this.getBoundingClientRect()")
      assert_operator day, :<=, done["top"]
      assert_operator done["bottom"], :<=, 415
    end
  end

  private
    def add(name, amount, category)
      @account.entries.create!(name: name, date: Date.current, amount: amount, currency: "USD", entryable: Transaction.new(category: category))
    end

    def open_entry(visit_window: false)
      visit_window ? visit(transaction_path(@entry)) : click_on(@entry.name)
      assert_selector "#{WINDOW} [data-phone-entry-target='tile']"
    end

    def pick_from_all(name)
      within WINDOW do
        click_on "All", exact: true
        find("[role='option']", text: name).click
        assert_no_selector "h3", text: "Category"
      end
    end

    def pick_currency(code)
      within WINDOW do
        find("[data-currency-screen-target='button']").click
        fill_in "Search currencies", with: code.downcase
        find("[data-currency-screen-target='list'] button[data-value='#{code}']").click
        assert_no_selector "h3", text: "Currency"
      end
    end

    def rate = Transaction.find(@entry.entryable_id).exchange_rate

    def shop_category = Rule.find_by(family: @user.family, name: "Corner")&.actions&.first&.value

    def category = Transaction.find(@entry.entryable_id).category

    # Longer than a field waits before it saves itself.
    def settle = sleep(0.8)

    # The fields, the buttons and the tiles of the window on the screen: left, top, width and height.
    def boxes
      find(WINDOW).evaluate_script(<<~JS)
        [...this.querySelectorAll(".segmented-control, .form-field, .form-field__input, .form-field__body button, .grid-cols-4 > *, section > .relative, summary, [data-DS--dialog-target] > div:last-child, [aria-label=Close]")]
          .filter((part) => part.checkVisibility() && !part.closest("[inert]:not(.form-field, details, [aria-hidden]), details > :not(summary)"))
          .map((part) => { const { left, top, width, height } = part.getBoundingClientRect(); return [left, top, width, height].map(Math.round).join(" "); })
      JS
    end
end
