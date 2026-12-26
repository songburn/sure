require "application_system_test_case"
require "support/phone_browser"

class PhoneEntryTest < ApplicationSystemTestCase
  include PhoneBrowser

  # What a 390 by 844 iPhone leaves: less the status bar, the keyboard and the row of arrows over it.
  ABOVE_KEYBOARD = 415

  setup do
    skip "needs Chrome DevTools" unless page.driver.browser.respond_to?(:execute_cdp)

    @user = users(:family_admin)
    @account = accounts(:depository)
    @user.update!(default_account: @account)
    @cafe = @user.family.categories.create!(name: "Cafe", color: "#ea580c", lucide_icon: "coffee")
    @pay = @user.family.categories.create!(name: "Pay", color: "#4da568", lucide_icon: "circle-dollar-sign")
    @rare = @user.family.categories.create!(name: "Rare", color: "#0891b2", lucide_icon: "shapes")
    @account.entries.create!(name: "Cafe on the corner", date: 2.days.ago, amount: 5, currency: "USD", entryable: Transaction.new(category: @cafe))
    @account.entries.create!(name: "June", date: 2.days.ago, amount: -5, currency: "USD", entryable: Transaction.new(category: @pay))

    %w[Food Bus Home Shoes Sport].each do |name|
      category = @user.family.categories.create!(name: name, color: "#2563eb", lucide_icon: "shapes")
      @account.entries.create!(name: name, date: 2.days.ago, amount: 5, currency: "USD", entryable: Transaction.new(category: category))
    end

    cdp "Network.enable"
    # The service worker would send the page's requests under the computer's name.
    cdp "Network.setBypassServiceWorker", bypass: true
    cdp "Network.setUserAgentOverride", userAgent: IPHONE
    cdp "Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true
    # Without the slide a screen is either there or not: during it a category is on both screens.
    cdp "Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ]
    sign_in @user
    visit transactions_path
  end

  teardown do
    if page.driver.browser.respond_to?(:execute_cdp)
      cdp "Emulation.clearDeviceMetricsOverride"
      cdp "Emulation.setEmulatedMedia", features: []
      cdp "Network.setUserAgentOverride", userAgent: ""
      cdp "Network.setBypassServiceWorker", bypass: false
    end
  end

  test "the amount and a tap on a category are enough" do
    open_form
    page.send_keys "48.5"
    within_form { click_on "Cafe" }
    save

    entry = newest
    assert_equal [ 48.5, "Cafe", @cafe, Date.current ], [ entry.amount, entry.name, entry.transaction.category, entry.date ]
  end

  test "the form is ready within the tap, with the amount focused" do
    page.execute_script("window.fetch = () => new Promise(() => {})")
    find("[data-testid='phone-entry']").evaluate_script("this.click()")

    assert_equal "entry_amount", page.evaluate_script("document.activeElement.id")
  end

  test "whatever a tap needs is there as soon as Turbo is" do
    script = <<~JS
      Object.defineProperty(window, "Turbo", {
        configurable: true,
        set(turbo) {
          Object.defineProperty(window, "Turbo", { value: turbo, writable: true });
          queueMicrotask(() => { window.readyWithTurbo = [ ...window.Stimulus.router.modulesByIdentifier.keys() ]; });
        }
      });
    JS
    added = cdp("Page.addScriptToEvaluateOnNewDocument", source: script)
    page.refresh
    wait_until { page.evaluate_script("!!window.readyWithTurbo") }

    assert_empty %w[DS--dialog phone-entry phone-entry-launcher transaction-form] - page.evaluate_script("window.readyWithTurbo")
  ensure
    cdp "Page.removeScriptToEvaluateOnNewDocument", identifier: added["identifier"] if added
  end

  test "a tap made before the scripts are there opens the form once they are" do
    script = <<~JS
      new MutationObserver((_, observer) => {
        const button = document.querySelector("[data-testid='phone-entry']");
        if (!button) return;
        observer.disconnect();
        window.tappedEarly = !window.Turbo;
        button.click();
      }).observe(document, { childList: true, subtree: true });
    JS
    added = cdp("Page.addScriptToEvaluateOnNewDocument", source: script)
    page.refresh

    assert_selector "dialog[open] #entry_amount"
    assert page.evaluate_script("window.tappedEarly")
    assert_current_path transactions_path
    assert_no_selector "[data-testid='phone-entry'][data-waiting]", visible: :all
  ensure
    cdp "Page.removeScriptToEvaluateOnNewDocument", identifier: added["identifier"] if added
  end

  test "opened twice, it makes two operations" do
    2.times do
      open_form
      page.send_keys "7"
      save
    end

    assert_equal 2, @account.entries.where(amount: 7, name: "Expense").count
  end

  test "income has categories of its own, a day is a tap away" do
    open_form
    page.send_keys "100"
    within_form do
      click_on "Income"
      assert_no_button "Cafe"
      click_on "Pay"
      click_on "Yesterday"
    end
    save

    entry = newest
    assert_equal [ -100, @pay, Date.yesterday ], [ entry.amount, entry.transaction.category, entry.date ]
  end

  test "a past name brings its category, OK on the keyboard does not save" do
    open_form
    page.send_keys "9"
    fill_in "phone_entry_name", with: "corn"
    within_form { click_on "Cafe on the corner" }
    assert_field "phone_entry_name", with: "Cafe on the corner"
    assert_selector "button[aria-pressed='true']", text: "Cafe"

    find("#phone_entry_name").send_keys(:enter)
    assert_selector "#phone_entry_form"
    save
    assert_equal [ "Cafe on the corner", @cafe ], [ newest.name, newest.transaction.category ]
  end

  test "all categories open on a screen of their own and the chosen one stands beside All" do
    open_form
    page.send_keys "9"
    within_form do
      # Not just any tile: a rare category takes the place of the last one.
      first_tile = find("[data-phone-entry-target='tile']", match: :first).text
      click_on "All"
      assert_selector "h3", text: "Category"
      fill_in "Search categories", with: "rar"
      assert_no_selector "[role='option']", text: "Cafe"
      find("[role='option']", text: "Rare").click

      assert_no_selector "h3", text: "Category"
      assert_selector "button[aria-pressed='true']", text: "Rare"
      assert_equal @rare.theme_color, tint_of("Rare")
      assert_equal 1, all("button[aria-pressed='true'] svg").size
      assert_operator contrast_of_icon("Rare"), :>, 4.5
      click_on first_tile, exact: true
      assert_no_button "Rare"
      assert_selector "button[aria-pressed='true']", text: first_tile
      click_on "All"
      find("[role='option']", text: "Rare").click
      assert_selector "button[aria-pressed='true']", text: "Rare"
    end
    save
    assert_equal @rare, newest.transaction.category
  end

  test "all categories: those of the type first, one of income turns the type to income" do
    open_form
    page.send_keys "100"
    within_form do
      click_on "All"
      # The categories off the tiles come after the page.
      assert_selector "[role='option']", text: "Rare"
      assert_equal %w[Rare Pay], option_names & %w[Rare Pay]
      assert_operator option_names.index("Cafe"), :<, option_names.index("Pay")
      fill_in "Search categories", with: "pay"
      find("[role='option']", text: "Pay").click

      assert_selector "[aria-current='true']", text: "Income"
      assert_selector "button[aria-pressed='true']", text: "Pay"
      click_on "All"
      assert_operator option_names.index("Pay"), :<, option_names.index("Cafe")
      click_on "Back"
    end
    save
    assert_equal [ -100, @pay ], [ newest.amount, newest.transaction.category ]
  end

  test "a refund stays income in a category of spending" do
    open_form
    page.send_keys "20"
    within_form do
      click_on "Income"
      click_on "All"
      find("[role='option']", text: "Cafe").click
      assert_selector "[aria-current='true']", text: "Income"
    end
    save
    assert_equal [ -20, @cafe ], [ newest.amount, newest.transaction.category ]
  end

  test "in a full row the chosen category takes the last one's place" do
    open_form
    frequent = within_form { all("[data-phone-entry-target='tile']").map(&:text) }
    assert_equal 7, frequent.size

    within_form do
      click_on "All"
      find("[role='option']", text: "Rare").click
      assert_button "Rare"
      assert_button "All"
      assert_equal frequent.first(6), all("[data-phone-entry-target='tile']").map(&:text)
      assert_equal 0, page.evaluate_script("[...document.querySelectorAll('dialog[open], dialog[open] *')].filter((e) => e.scrollLeft > 0).length"), "the form moved aside"

      click_on "All"
      assert_selector "[role='option'][aria-selected='true']", text: "Rare"
      click_on "Back"
      click_on "Rare"
      assert_no_button "Rare"
      assert_equal frequent, all("[data-phone-entry-target='tile']").map(&:text)
    end
  end

  test "the search stands at the bottom and Back leaves the choice alone" do
    open_form
    within_form do
      click_on "Cafe"
      click_on "All"
      search = find("input[type='search']")
      assert_operator bottom_of(search), :>, 760
      assert_operator bottom_of(find("[role='option']", text: "Cafe")), :<, search.evaluate_script("this.getBoundingClientRect().top")
    end

    show_keyboard
    within_form do
      assert_operator bottom_of(find("input[type='search']")), :<=, ABOVE_KEYBOARD
      click_on "Back"
      assert_selector "button[aria-pressed='true']", text: "Cafe"
    end
  end

  test "what is found stands right over the search, from the first match on" do
    ("A".."Z").each { |letter| @user.family.categories.create!(name: "Rare #{letter}", color: "#0891b2", lucide_icon: "shapes") }
    visit transactions_path
    open_form
    within_form do
      click_on "All"
      assert_selector "[role='option']", text: "Rare Z"
      page.execute_script("const list = document.querySelector('dialog[open] [data-category-select-target=list]'); list.scrollTop = list.scrollHeight")
      fill_in "Search categories", with: "r"
      assert_equal 0, page.evaluate_script("document.querySelector('dialog[open] [data-category-select-target=list]').scrollTop")

      fill_in "Search categories", with: "caf"
      assert_operator gap_over("Search categories", find("[role='option']", text: "Cafe")), :<, 150
      fill_in "Search categories", with: "cafe"
      assert_operator gap_over("Search categories", find("[role='option']", text: "Cafe")), :<, 40
      click_on "Back"

      click_on "USD"
      fill_in "Search currencies", with: "zlot"
      assert_operator gap_over("Search currencies", find_button("PLN")), :<, 40
    end
  end

  test "the currency is chosen on a screen of its own, the family's first, and searched by name" do
    @account.entries.create!(name: "Prague", date: 2.days.ago, amount: 5, currency: "CZK", entryable: Transaction.new)
    visit transactions_path
    open_form
    within_form do
      click_on "USD"
      assert_selector "h3", text: "Currency"
      assert_equal "USD", currency_codes.first
      assert_includes currency_codes.first(5), "CZK"
      assert_equal currency_codes.uniq, currency_codes
      assert_equal @user.family.enabled_currency_codes.sort, currency_codes.sort

      { "zlot" => "PLN", "pln" => "PLN", "tether" => "USDT" }.each do |letters, code|
        fill_in "Search currencies", with: letters
        assert_equal [ code ], currency_codes
      end
      fill_in "Search currencies", with: "nothing"
      assert_text "No such currency"

      fill_in "Search currencies", with: "zlot"
      find_field("Search currencies").send_keys(:enter)
      click_on "PLN"
      assert_no_selector "h3", text: "Currency"
      assert_button "PLN"
      assert_selector "[data-money-field-target='symbol']", text: "zł"
    end

    # With no amount yet, it is what gets typed next.
    page.send_keys "12"
    within_form do
      find_button("PLN").click
      assert_equal "USD", currency_codes.first
      assert_selector "button[aria-pressed='true']", text: "PLN"
      click_on "Back"
      fill_in "Exchange rate", with: "0.25"
    end
    save
    assert_equal [ 12, "PLN" ], [ newest.amount, newest.currency ]
  end

  test "currencies are named in the language of the app" do
    @user.update!(locale: "ru")
    visit transactions_path
    open_form
    within_form do
      click_on "USD"
      fill_in "Поиск валюты", with: "злот"
      assert_equal [ "PLN" ], currency_codes
      assert_button "Польский злотый"
    end
  end

  test "a swipe to the right leads back, a short one or a scroll does not" do
    open_form
    within_form { click_on "All" }

    swipe [ 60, 400 ], [ 130, 405 ], pause: 0.3
    assert_selector "h3", text: "Category"
    assert_equal 0, find("h3", text: "Category").evaluate_script("this.closest('[data-open]').getBoundingClientRect().left")
    swipe [ 60, 600 ], [ 90, 300 ]
    assert_selector "h3", text: "Category"

    swipe [ 5, 400 ], [ 300, 410 ]
    assert_no_selector "h3", text: "Category"
    within_form do
      click_on "All"
      find("[role='option']", text: "Rare").click
      assert_selector "button[aria-pressed='true']", text: "Rare"
    end
  end

  test "OK on the keyboard does not create a category from the letters searched" do
    open_form
    within_form do
      click_on "All"
      fill_in "Search categories", with: "ca"
      assert_no_difference "Category.count" do
        find("input[type='search']").send_keys(:enter)
        find("[role='option']", text: "Cafe").click
        assert_selector "button[aria-pressed='true']", text: "Cafe"
      end
    end
  end

  test "a missing category is created from the search" do
    open_form
    page.send_keys "9"
    within_form do
      click_on "All"
      fill_in "Search categories", with: "Garden"
      click_on 'Create "Garden"'
      assert_selector "button[aria-pressed='true']", text: "Garden"
    end
    save
    assert_equal "Garden", newest.transaction.category.name
  end

  test "the plus gives way to the bar of selected operations" do
    find("#toggle-checkboxes-button").click
    first("input[type='checkbox'][data-bulk-select-target='row']").click
    assert_selector "[data-bulk-select-target='selectionBar']"
    assert_no_selector "[data-testid='phone-entry']"
  end

  test "the search opens over the toolbar and Cancel gives it back" do
    find("[data-testid='transactions-search-open']").click
    assert_field "Search all dates", focused: true
    assert_no_selector "#toggle-checkboxes-button"

    fill_in "Search all dates", with: "corn"
    click_on "Cancel"
    assert_selector "#toggle-checkboxes-button"
    assert_no_selector "#transactions-found"

    find("[data-testid='transactions-search-open']").click
    fill_in "Search all dates", with: "corn\n"
    assert_selector "#total-transactions", text: "1 transaction"
    click_on "Cancel"
    assert_selector "#toggle-checkboxes-button"
    assert_no_field "Search all dates"
  end

  test "the button stays above the keyboard" do
    open_form
    show_keyboard

    assert_operator bottom_of(find("[form='phone_entry_form']")), :<=, ABOVE_KEYBOARD
  end

  test "the window makes room for the keyboard smoothly, for spending and for income" do
    cdp "Emulation.setEmulatedMedia", features: []
    [ "Expense", "Income" ].each do |type|
      open_form
      within_form { click_on type }
      settled
      assert_smooth_keyboard ABOVE_KEYBOARD
      visit transactions_path
    end
  end

  test "suggested names do not push the day under the button" do
    open_form
    show_keyboard
    fill_in "phone_entry_name", with: "corn"
    within_form { assert_button "Cafe on the corner" }

    button_top = find("[form='phone_entry_form']").evaluate_script("this.getBoundingClientRect().top")
    within_form { assert_operator bottom_of(find_button("Yesterday")), :<=, button_top }
  end

  test "tiles are square when there is room, and More waits for the keyboard to close" do
    open_form
    within_form { assert_selector "summary", text: "MORE" }
    assert_equal 1, tile_proportion

    show_keyboard 500
    assert_equal 1, tile_proportion
    within_form { assert_no_selector "summary", text: "MORE" }

    show_keyboard
    assert_operator tile_proportion, :>, 1
  end

  test "More stays in sight with the keyboard once opened" do
    open_form
    within_form { find("summary", text: "MORE").click }
    show_keyboard
    within_form { assert_selector "summary", text: "MORE" }
  end

  test "before the rest of the form arrives, the tiles and the amount are enough" do
    withhold_the_rest
    open_form
    page.send_keys "12"
    within_form do
      click_on "All"
      assert_text "Loading the other categories"
      assert_selector "[role='option']", text: "Cafe"
      assert_no_selector "[role='option']", text: "Rare"
      click_on "Back"
      click_on "Cafe"
    end
    save

    assert_equal [ 12, @cafe, @account ], [ newest.amount, newest.transaction.category, newest.account ]
  end

  test "the rest of the form arrives into an open one and leaves the choice alone" do
    withhold_the_rest
    open_form
    page.send_keys "100"
    within_form do
      click_on "Income"
      click_on "Pay"
      page.execute_script("window.giveTheRest()")
      assert_no_selector "[data-phone-entry-target='loading']", visible: :all

      assert_selector "button[aria-pressed='true']", text: "Pay"
      click_on "All"
      assert_selector "[role='option'][aria-selected='true']", text: "Pay", count: 1
      assert_equal %w[Pay Rare], option_names & %w[Pay Rare]
      click_on "Back"
      find("summary", text: "MORE").click
      fill_in "Note", with: "Bonus"
    end
    save

    assert_equal [ -100, @pay, "Bonus" ], [ newest.amount, newest.transaction.category, newest.notes ]
  end

  test "a past name brings a category that is still on its way" do
    @account.entries.create!(name: "Oddity", date: 1.year.ago, amount: 5, currency: "USD", entryable: Transaction.new(category: @rare))
    withhold_the_rest
    open_form
    fill_in "phone_entry_name", with: "oddi"
    within_form do
      click_on "Oddity"
      page.execute_script("window.giveTheRest()")
      assert_selector "button[aria-pressed='true']", text: "Rare"
    end
  end

  test "without a default account the choice of one is there at once, and stays when the rest arrives" do
    @user.update!(default_account: nil)
    withhold_the_rest
    open_form
    page.send_keys "15"
    within_form do
      find("button[aria-haspopup='listbox']", text: "Select an Account").click
      find("[role='option']", text: @account.name).click
      page.execute_script("window.giveTheRest()")
      assert_field "Note"
      assert_selector "button[aria-haspopup='listbox']", text: @account.name
      click_on "Cafe"
    end
    save

    assert_equal [ 15, @cafe, @account ], [ newest.amount, newest.transaction.category, newest.account ]
  end

  test "the rest of the form is asked for once, and again when a category is added" do
    open_form
    within_form { find("summary", text: "MORE").click }
    assert_field "Note"
    close_form

    asked = 0
    count = ->(event) { asked += 1 if event.payload.values_at(:controller, :action) == %w[TransactionsController new] }
    ActiveSupport::Notifications.subscribed(count, "process_action.action_controller") do
      visit_by_turbo tags_path
      visit_by_turbo transactions_path
      open_form
      within_form { click_on "All" }
      assert_selector "[role='option']", text: "Rare"
      assert_equal 0, asked
      close_form

      @user.family.categories.create!(name: "Fresh", color: "#0891b2", lucide_icon: "shapes")
      visit_by_turbo tags_path
      visit_by_turbo transactions_path
      open_form
      within_form { click_on "All" }
      assert_selector "[role='option']", text: "Fresh"
      assert_equal 1, asked
    end
  end

  private
    # A page whose request for the rest of the form is answered only by giveTheRest().
    def withhold_the_rest
      cdp "Page.enable"
      script = cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
        const ask = window.fetch;
        const permitted = new Promise((resolve) => { window.giveTheRest = resolve; });
        window.fetch = async (...request) => {
          if (request[0] === "/transactions/new") await permitted;
          return ask(...request);
        };
      JS
      visit transactions_path
    ensure
      cdp "Page.removeScriptToEvaluateOnNewDocument", identifier: script["identifier"] if script
    end

    def close_form = page.execute_script("document.querySelector('dialog[open]').close()")

    def visit_by_turbo(path)
      page.execute_script("Turbo.visit(arguments[0])", path)
      assert_current_path path, ignore_query: true
      assert_no_selector "html[aria-busy]"
    end

    def gap_over(search, row) = find_field(search).evaluate_script("this.getBoundingClientRect().top") - bottom_of(row)

    def tint_of(label) = find_button(label).evaluate_script("this.style.getPropertyValue('--tint-ink')")

    # Of the icon against the fill of its tile, as drawn: the icon may be told a colour by a script.
    def contrast_of_icon(label)
      colours = find_button(label).evaluate_script(<<~JS)
        [getComputedStyle(this).backgroundColor, getComputedStyle(this.querySelector("svg")).color].map((colour) => {
          const context = Object.assign(document.createElement("canvas"), { width: 1, height: 1 }).getContext("2d");
          context.fillStyle = colour;
          context.fillRect(0, 0, 1, 1);
          return [...context.getImageData(0, 0, 1, 1).data].slice(0, 3);
        })
      JS
      ThemeColor.send(:luminance, colours.first).then do |fill|
        darker, lighter = [ fill, ThemeColor.send(:luminance, colours.last) ].sort
        (lighter + 0.05) / (darker + 0.05)
      end
    end

    def option_names = all("[data-category-select-target='option']").map { |option| option["data-category-name"] }

    def currency_codes = all("[data-currency-screen-target='list'] button").map { |row| row["data-value"] }

    def tile_proportion
      find("[data-phone-entry-target='tile']", text: "Cafe").evaluate_script("this.offsetWidth / this.offsetHeight").round(1)
    end

    def show_keyboard(height = ABOVE_KEYBOARD, **) = super

    def bottom_of(element) = element.evaluate_script("this.getBoundingClientRect().bottom")

    def open_form
      find("[data-testid='phone-entry']").click
      assert_selector "dialog[open] #phone_entry_form"
    end

    def within_form(&) = within("dialog[open]", &)

    def save
      find("[form='phone_entry_form']").click
      assert_no_selector "#phone_entry_form"
      # In the list at once, on the server a moment later.
      assert_no_selector "[data-pending-entry]"
    end

    def newest = @account.entries.order(:created_at).last
end
