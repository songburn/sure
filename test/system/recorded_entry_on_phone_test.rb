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

  test "the window opened by the tap has the fields where they are going to be" do
    hold_requests
    click_on @entry.name
    before = places("[data-opening-amount]", "[data-opening-name]")
    release_requests
    assert_selector "#{WINDOW} [data-phone-entry-target='tile']"
    assert_equal before, places("#entry_amount", "#phone_entry_name")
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

    def category = Transaction.find(@entry.entryable_id).category

    # Longer than a field waits before it saves itself.
    def settle = sleep(0.8)

    def places(*fields)
      fields.map { |field| find("#{WINDOW} #{field}").evaluate_script("Math.round(this.closest('.form-field').getBoundingClientRect().top)") }
    end
end
