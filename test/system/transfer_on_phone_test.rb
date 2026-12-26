require "application_system_test_case"
require "support/phone_browser"

# «Transfer» in the window of a new operation on a phone: made of the parts of «Expense» and «Income».
class TransferOnPhoneTest < ApplicationSystemTestCase
  include PhoneBrowser

  # What a 390 by 844 iPhone leaves: less the status bar, the keyboard and the row of arrows over it.
  ABOVE_KEYBOARD = 415
  # What stands in the same place whatever the type.
  SHARED_PARTS = [ ".segmented-control", "[data-controller~='money-field']", "button[form]" ].freeze

  setup do
    skip "needs Chrome DevTools" unless devtools?

    @user = users(:family_admin)
    @from = accounts(:depository)
    @to = accounts(:credit_card)
    @user.update!(default_account: @from)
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

  test "it stands where the window of an expense stood and keeps the amount and the day" do
    open_form
    page.send_keys "48+0.5"
    click_on "Yesterday"
    expense = places
    open_transfer

    assert_equal expense, places
    assert_equal "48.50", find("[data-phone-entry-target='amount']").value
    assert_selector "button[aria-pressed='true']", text: "Yesterday"

    click_on "Expense"
    assert_selector "#phone_entry_form"
    assert_equal "48.50", find("[data-phone-entry-target='amount']").value
    assert_selector "button[aria-pressed='true']", text: "Yesterday"
  end

  test "a closed window leaves nothing to the next one" do
    open_form
    page.send_keys "48"
    open_transfer
    find("dialog[open] button[title='Close']").click
    assert_no_selector "dialog[open]"

    open_form
    assert_equal "", find("[data-phone-entry-target='amount']").value
    assert_selector "button[aria-pressed='true']", text: "Today"
  end

  test "the amount, where to and a day are enough" do
    open_form
    open_transfer
    page.send_keys "500"
    choose_account "to", @to
    click_on "Yesterday"
    save

    transfer = newest
    assert_equal [ @from, @to, 500, Date.yesterday ], [ transfer.from_account, transfer.to_account, transfer.amount, transfer.date ]
    assert_empty transfer.fee_transactions
  end

  test "the amount is in the currency of the account it leaves, the rate comes for another one" do
    euros = @user.family.accounts.create!(name: "Euros", balance: 1000, currency: "EUR", accountable: Depository.new)
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: Date.current, rate: 1.25)
    open_form
    open_transfer
    assert_selector "[data-money-field-target='symbol']", text: "$"
    page.send_keys "100"

    choose_account "from", euros
    assert_selector "[data-money-field-target='symbol']", text: "€"
    choose_account "to", @from
    assert_text "125.00 USD"
    find("summary", text: "MORE").click
    fill_in "Outgoing transfer fee", with: "2"
    save

    transfer = newest
    assert_equal [ 100, "EUR" ], transfer.outflow_transaction.entry.then { |entry| [ entry.amount, entry.currency ] }
    assert_equal [ -125, "USD" ], transfer.inflow_transaction.entry.then { |entry| [ entry.amount, entry.currency ] }
    assert_equal 2, transfer.derived_source_fee_amount
  end

  test "an account chosen on one side is not offered on the other" do
    open_form
    open_transfer
    assert_not_includes offered("to"), @from.name
    assert_includes offered("from"), @to.name

    choose_account "to", @to
    assert_not_includes offered("from"), @to.name
    assert_includes offered("from"), @from.name
  end

  test "the accounts change places, also with only one of them chosen" do
    euros = @user.family.accounts.create!(name: "Euros", balance: 1000, currency: "EUR", accountable: Depository.new)
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: Date.current, rate: 1.25)
    open_form
    open_transfer
    page.send_keys "100"
    click_on "Swap accounts"
    assert_equal [ "Select account", @from.name ], chosen

    choose_account "from", euros
    assert_text "125.00 USD"
    2.times { click_on "Swap accounts" }
    assert_equal [ euros.name, @from.name ], chosen
    assert_equal [ [ euros.name ], [ @from.name ] ], [ marked("from"), marked("to") ]
    assert_not_includes offered("from"), @from.name
    assert_selector "[data-money-field-target='symbol']", text: "€"
    save

    assert_equal [ euros, @from ], [ newest.from_account, newest.to_account ]
  end

  test "without an account its list opens and nothing is sent" do
    open_form
    open_transfer
    page.send_keys "100"
    click_button "Add"

    assert_selector "[role='listbox']"
    find("[role='option'][data-value='#{@to.id}']").click
    save
    assert_equal [ @from, @to ], [ newest.from_account, newest.to_account ]
  end

  test "the window makes room for the keyboard smoothly, and the button stays above it" do
    cdp "Emulation.setEmulatedMedia", features: []
    open_form
    open_transfer
    settled
    assert_smooth_keyboard ABOVE_KEYBOARD
    assert_no_selector "summary", text: "MORE"
    assert_operator find("button[form]").evaluate_script("this.getBoundingClientRect().bottom"), :<=, ABOVE_KEYBOARD
  end

  test "a tap on an account closes the keyboard, which would cover the list" do
    open_form
    open_transfer
    assert_equal "transfer_amount", page.evaluate_script("document.activeElement.id")

    # The button of a select takes no focus from the field on an iPhone.
    find("#to_account_id_trigger").evaluate_script("this.click()")
    assert_selector "[role='listbox']"
    assert_not_equal "transfer_amount", page.evaluate_script("document.activeElement.id")
  end

  private
    def open_form
      find("[data-testid='phone-entry']").click
      assert_selector "#phone_entry_form"
    end

    def open_transfer
      find("dialog[open]").click_link("Transfer")
      assert_selector "#phone_transfer_form"
    end

    def choose_account(side, account)
      find("##{side}_account_id_trigger").click
      find("[role='option'][data-value='#{account.id}']").click
    end

    # The names in the list of a side, those left out not counted.
    def offered(side) = options(side, ":not([hidden])")
    def marked(side) = options(side, "[aria-selected='true']")

    def options(side, state)
      page.evaluate_script(<<~JS)
        [...document.querySelector("##{side}_account_id_trigger").closest("[data-controller~=select]").querySelectorAll("[role=option]#{state}")].map((option) => option.dataset.filterName)
      JS
    end

    def chosen = %w[from to].map { |side| find("##{side}_account_id_trigger").evaluate_script("(this.querySelector('.truncate') || this).textContent.trim()") }

    def save
      click_button "Add"
      assert_no_selector "#phone_transfer_form"
      assert_text "Transfer created"
    end

    def newest = Transfer.order(:created_at).last

    def places
      SHARED_PARTS.map { |part| find("dialog[open] #{part}", match: :first).evaluate_script("(({ x, y, width, height }) => [x, y, width, height].map(Math.round))(this.getBoundingClientRect())") }
    end
end
