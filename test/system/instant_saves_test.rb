require "application_system_test_case"
require "support/phone_browser"

class InstantSavesTest < ApplicationSystemTestCase
  include PhoneBrowser

  setup do
    skip "needs Chrome DevTools" unless devtools?

    @user = users(:family_admin)
    @account = accounts(:depository)
    @user.update!(locale: "en", default_account: @account)
    @cafe = @user.family.categories.create!(name: "Cafe", color: "#ea580c", lucide_icon: "coffee")
    @bus = @user.family.categories.create!(name: "Bus", color: "#2563eb", lucide_icon: "bus")
    @entry = @account.entries.create!(name: "Cafe on the corner", date: Date.current, amount: 5, currency: "USD",
      entryable: Transaction.new(category: @cafe))

    @account.entries.create!(name: "Ticket", date: 2.days.ago, amount: 3, currency: "USD", entryable: Transaction.new(category: @bus))

    start_phone user_agent: IPHONE
    sign_in @user
    visit transactions_path
    page.execute_script("window.localStorage.clear()")
    assert_text @entry.name
  end

  teardown do
    stop_phone if devtools?
  end

  test "a new operation stands in the list before the server answers" do
    hold_saves
    add_operation "1234.5"

    within(pending_entry) do
      assert_text "Bus"
      assert_text "-$1,234.50"
      assert_equal IconBalance.translate("bus"), find("[data-pending-icon] svg").evaluate_script("this.style.translate")
    end
    assert_equal "saving", pending_entry["data-state"]
    assert_equal "entry-group-#{Date.current}", pending_entry.evaluate_script("this.closest('[id^=entry-group]').id")
    assert_equal 0, recorded(1234.5).count

    release_saves
    assert_eventually { recorded(1234.5).one? }
    assert_no_selector "[data-pending-entry]"
    assert_selector "##{dom_id(recorded(1234.5).first)}", text: "$1,234.50"
    assert_empty stored
  end

  test "an operation with nothing but an amount stands in the list too" do
    hold_saves
    add_operation "86", category: nil
    within(pending_entry) do
      assert_text "Expense"
      assert_text "Uncategorized"
      assert_text "-$86.00"
    end

    release_saves
    assert_no_selector "[data-pending-entry]"
    assert_equal [ "Expense" ], recorded(86).map(&:name)
  end

  test "an operation still on its way stays in sight in another month and goes once the list has it" do
    hold_saves
    add_operation "91"
    within("[data-testid=transactions-period]") { first("a[aria-label]").click }
    assert_current_path(/start_date/)
    assert_no_text @entry.name
    assert_equal "saving", pending_entry["data-state"]

    release_saves
    assert_eventually { recorded(91).one? }
    assert_no_selector "[data-pending-entry]"
  end

  test "an operation entered without a connection waits in the list and is sent when it is back" do
    offline
    add_operation "77"

    assert_selector "[data-pending-entry][data-state='failed']", text: "Not saved"
    assert_no_selector "#connection-error-toast"
    within(pending_entry) { click_on "Try again" }
    assert_selector "[data-pending-entry][data-state='failed']"

    online
    page.execute_script("window.dispatchEvent(new Event('online'))")
    assert_no_selector "[data-pending-entry]"
    assert_equal 1, recorded(77).count
    assert_empty stored
  end

  test "an operation the server has not taken outlives a closed app" do
    break_saves
    add_operation "78"
    assert_selector "[data-pending-entry][data-state='failed']"
    assert_equal 0, recorded(78).count

    visit transactions_path
    assert_selector "##{dom_id(@entry)}"
    assert_eventually { recorded(78).one? }
    assert_no_selector "[data-pending-entry]"
  end

  test "an operation whose answer got lost is recorded once" do
    lose_answers
    add_operation "79"
    assert_selector "[data-pending-entry][data-state='failed']"
    assert_equal 1, recorded(79).count

    page.execute_script("window.fetch = window.realFetch")
    within(pending_entry) { click_on "Try again" }
    assert_no_selector "[data-pending-entry]"
    assert_equal 1, recorded(79).count
  end

  test "an unsaved operation can be thrown away" do
    break_saves
    add_operation "80"
    within(pending_entry) { click_on "Discard" }
    within("dialog[open]") { click_on "Discard" }

    assert_no_selector "[data-pending-entry]"
    assert_empty stored
    assert_equal 0, recorded(80).count
  end

  test "an operation the server refuses comes back as a form" do
    page.execute_script(<<~JS)
      const real = window.fetch;
      window.fetch = (url, options) => {
        options?.body?.set?.("entry[date]", "");
        return real(url, options);
      };
    JS
    add_operation "81", stays: true

    assert_selector "dialog[open] #phone_entry_form", text: "Date can't be blank"
    assert_no_selector "[data-pending-entry]"
    assert_empty stored
    assert_equal 0, recorded(81).count
  end

  test "an operation of a day that is not in the list gets a day of its own" do
    hold_saves
    @account.entries.where(date: Date.yesterday).destroy_all
    visit transactions_path
    hold_saves
    add_operation("82") { click_on "Yesterday" }

    tray = find("[data-pending-tray='#{Date.yesterday}']")
    assert_match(/#{Date.yesterday.day}/, tray.text)
    release_saves
    assert_selector "#entry-group-#{Date.yesterday}"
    assert_no_selector "[data-pending-tray]"
  end

  test "a refresh of the page keeps an operation on its way in the list" do
    hold_saves
    add_operation "83"
    assert_selector "[data-pending-entry]"
    page.execute_script("Turbo.visit(location.href, { action: 'replace' })")
    sleep 1

    assert_selector "[data-pending-entry]", count: 1
    release_saves
    assert_no_selector "[data-pending-entry]"
    assert_equal 1, recorded(83).count
  end

  test "a window opened while the list is being refreshed stays open, and the list is refreshed after it" do
    hold_saves
    add_operation "85"
    hold_requests
    release_saves
    assert_eventually { page.evaluate_script("window.held.length") >= 1 }
    click_on @entry.name
    assert_selector "dialog[data-opening]"
    release_requests
    assert_field "entry[name]", with: @entry.name
    sleep 1
    assert_field "entry[name]", with: @entry.name

    within("dialog[open]") { find("[aria-label='Close']").click }
    assert_no_selector "[data-pending-entry]"
    assert_selector "##{dom_id(recorded(85).first)}"
  end

  test "the chosen category shows at once and goes back when it is not saved" do
    open_categories
    hold_answer
    pick "Bus"

    assert_selector "#category_name_mobile_#{@entry.transaction.id}", text: "Bus"
    assert_no_selector "[data-ds--popover-target='content']:not(.hidden)"
    assert_equal @cafe, @entry.transaction.reload.category
    drawn = icon_look
    page.execute_script("window.answer()")
    assert_eventually { @entry.transaction.reload.category == @bus }

    visit transactions_path
    icon = category_icon
    assert_equal icon_look, drawn, "the icon has to look the same before and after the server answers"
    open_categories
    offline
    pick "Cafe"
    assert_selector "#connection-error-toast", text: "Not saved"
    assert_selector "#category_name_mobile_#{@entry.transaction.id}", text: "Bus"
    assert_equal icon, category_icon
  end

  test "a category the title already names is not repeated, and the row keeps its height" do
    height = row_height(@entry)
    @entry.update!(name: "Cafe")
    visit transactions_path
    category = "#category_name_mobile_#{@entry.transaction.id}"
    assert_no_selector category
    assert_equal height, row_height(@entry)

    open_categories
    hold_answer
    pick "Bus"
    assert_selector category, text: "Bus"
    assert_equal height, row_height(@entry)
    page.execute_script("window.answer()")
    assert_eventually { @entry.transaction.reload.category == @bus }

    visit transactions_path
    open_categories
    pick "Cafe"
    assert_no_selector category
    assert_eventually { @entry.transaction.reload.category == @cafe }
    assert_no_selector category

    visit transactions_path
    open_categories
    offline
    pick "Bus"
    assert_selector "#connection-error-toast", text: "Not saved"
    assert_no_selector category
  end

  test "a new operation without a name does not repeat its category" do
    hold_saves
    add_operation "85"
    within(pending_entry) { assert_text "Bus", count: 1 }
    height = pending_entry.evaluate_script("this.getBoundingClientRect().height")

    release_saves
    assert_eventually { recorded(85).one? }
    assert_selector "##{dom_id(recorded(85).first)}", text: "Bus"
    assert_equal height, row_height(recorded(85).first)
  end

  test "a category chosen after the sign-in expired goes back" do
    open_categories
    Session.where(user: @user).destroy_all
    pick "Bus"

    assert_selector "#connection-error-toast", text: "your sign-in has expired"
    assert_selector "#category_name_mobile_#{@entry.transaction.id}", text: "Cafe"
  end

  test "a deleted operation leaves the list at once" do
    hold_saves
    delete_operation

    assert_no_selector "dialog[open]"
    assert_no_text @entry.name
    assert Entry.exists?(@entry.id)
    release_saves
    assert_eventually { !Entry.exists?(@entry.id) }
    assert_no_selector "##{dom_id(@entry)}", visible: :all
  end

  test "an operation that was not deleted comes back, and is deleted on another try" do
    open_operation
    offline
    confirm_deletion

    assert_selector "#connection-error-toast", text: "Not saved: no connection"
    assert_text @entry.name
    assert Entry.exists?(@entry.id)

    online
    within("#connection-error-toast") { click_on "Try again" }
    assert_eventually { !Entry.exists?(@entry.id) }
    assert_no_text @entry.name
    assert_no_selector "#connection-error-toast"
  end

  test "the question before deleting still stops it" do
    open_operation
    within("dialog[open]") { click_on "Delete" }
    within("#confirm-dialog") { find("button[value='cancel']").click }

    assert_text @entry.name
    assert Entry.exists?(@entry.id)
  end

  test "a server that does not answer counts as a failure" do
    open_operation
    page.execute_script(<<~JS)
      const real = AbortSignal.timeout;
      AbortSignal.timeout = (ms) => real.call(AbortSignal, ms > 5000 ? 300 : ms);
      window.fetch = (url, { signal }) => new Promise((_, reject) => {
        signal.addEventListener("abort", () => reject(signal.reason));
      });
    JS
    confirm_deletion

    assert_selector "#connection-error-toast", text: "The server is not answering"
    assert_text @entry.name
  end

  test "a request of Turbo's that hangs counts as a failure too" do
    open_categories
    hang
    pick "Bus"
    assert_selector "#connection-error-toast", text: "The server is not answering"
    assert_selector "#category_name_mobile_#{@entry.transaction.id}", text: "Cafe"
    within("#connection-error-toast") { find("[aria-label='Close']").click }

    click_on @entry.name
    assert_selector "dialog[data-opening]"
    assert_selector "#connection-error-toast", text: "Couldn't open it: the server is not answering"
    assert_no_selector "dialog[open]"

    unhang
    open_operation
    hang
    field = find("dialog[open] [name='entry[name]']")
    field.set("Bakery")
    field.send_keys(:tab)
    within("dialog[open]") { assert_text "The server is not answering" }
  ensure
    unhang
  end

  test "a tap on the amount opens the window at once too" do
    hold_requests
    find("##{dom_id(@entry)} [data-row-amount]").click
    assert_selector "dialog[data-opening]", text: @entry.name
  end

  test "a bill is marked paid at once, and unmarked when it was not saved" do
    bill = create_bill
    occurrence = bill.recurring_occurrences.detect(&:overdue?)
    row = "##{dom_id(occurrence, :payment)}"
    visit bills_path
    find(row).click
    within("dialog[open]") { click_on I18n.t("bills.find_payment") }
    assert_link "Mark paid"
    break_saves
    click_on "Mark paid"

    assert_selector "#connection-error-toast", text: "Not saved"
    assert_no_selector "#{row}[data-paid]"
    assert_not occurrence.reload.paid?

    page.execute_script("window.fetch = window.realFetch")
    hold_saves
    within("#connection-error-toast") { click_on "Try again" }
    assert_selector "#{row}[data-paid]", text: "Paid"
    release_saves
    assert_eventually { occurrence.reload.paid? }
    assert_no_selector "#{row}[data-paid]"
  end

  test "a bill whose row is not on the page is marked paid by Turbo, which says when it was not saved" do
    occurrence = create_bill.recurring_occurrences.detect(&:overdue?)
    visit bills_path
    row = find("##{dom_id(occurrence, :payment)}")
    row.click
    within("dialog[open]") { click_on I18n.t("bills.find_payment") }
    assert_link "Mark paid"
    row.execute_script("this.removeAttribute('id')")
    offline
    click_on "Mark paid"
    assert_selector "#connection-error-toast", text: "Not saved: no connection"

    online
    within("#connection-error-toast") { click_on "Try again" }
    assert_eventually { occurrence.reload.paid? }
  end

  test "an operation saved after its page was left is in the list on the way back" do
    hold_saves
    add_operation "84"
    within("nav[data-viewport-target='bottomNav']") { click_on "Reports" }
    assert_current_path reports_path, ignore_query: true
    release_saves
    assert_eventually { recorded(84).one? }
    sleep 1
    page.go_back

    assert_selector "##{dom_id(recorded(84).first)}"
    assert_no_selector "[data-pending-entry]"
  end

  test "the window of an operation opens with what the row says" do
    hold_requests
    click_on @entry.name

    within("dialog[open][data-opening]") do
      assert_selector ".segmented-control__segment--active", text: "Expense"
      assert_equal "5.00", find("[data-opening-amount]").value
      assert_equal @entry.name, find("input[data-opening-name]").value
      assert_no_field "entry[name]"
    end
    page.execute_script("window.shell = document.querySelector('dialog[open]')")
    release_requests
    assert_field "entry[name]", with: @entry.name
    assert page.evaluate_script("window.shell === document.querySelector('dialog[open]')"), "the window was replaced"
    assert_no_selector "dialog[data-opening]"
  end

  test "a window closed before the server answers stays closed" do
    hold_requests
    click_on @entry.name
    # Still on its way up, the window would take the tap somewhere else.
    settled
    within("dialog[open]") { find("[aria-label='Close']").click }
    assert_no_selector "dialog[open]"
    release_requests
    sleep 1
    assert_no_selector "dialog[open]"

    click_on @entry.name
    assert_field "entry[name]", with: @entry.name
  end

  test "a window that could not be loaded closes and says why" do
    offline
    click_on @entry.name

    assert_selector "#connection-error-toast", text: "Couldn't open it"
    assert_no_selector "dialog[open]"
  end

  test "privacy mode covers the amount in the opening window" do
    page.execute_script("document.documentElement.classList.add('privacy-mode')")
    hold_requests
    click_on @entry.name

    assert_selector "dialog[data-opening] [data-opening-amount].privacy-sensitive"
  end

  private
    def add_operation(amount, category: "Bus", stays: false)
      find("[data-testid='phone-entry']").click
      assert_selector "dialog[open] #phone_entry_form"
      page.send_keys amount
      within("dialog[open]") do
        click_on category if category
        yield if block_given?
        find("[form='phone_entry_form']").click
      end
      assert_no_selector "#phone_entry_form" unless stays
    end

    # Every request stops in the browser and is never let go; the limit is cut to a second.
    def hang
      page.execute_script(<<~JS)
        window.realTimeout ??= AbortSignal.timeout;
        AbortSignal.timeout = (ms) => window.realTimeout.call(AbortSignal, ms > 5000 ? 1000 : ms);
      JS
      cdp "Fetch.enable", patterns: [ { urlPattern: "*/transactions/*" } ]
    end

    def unhang = cdp("Fetch.disable")

    def pending_entry = find("[data-pending-entry]")

    def recorded(amount) = @account.entries.where(amount: amount)

    def stored = JSON.parse(page.evaluate_script("window.localStorage.getItem('pendingEntries:#{@user.id}')") || "[]")

    def open_operation
      click_on @entry.name
      assert_field "entry[name]", with: @entry.name
    end

    def delete_operation
      open_operation
      confirm_deletion
    end

    def confirm_deletion
      within("dialog[open]") { click_on "Delete" }
      within("#confirm-dialog") { click_on "Delete" }
    end

    def category_cell = find("#category_menu_mobile_transaction_#{@entry.transaction.id}")

    def category_icon = category_cell.find("button")["innerHTML"]

    # What the icon shows and where: its lines, its size, its colour and its shift.
    def icon_look
      category_cell.find("svg").evaluate_script(<<~JS)
        [this.innerHTML, this.getBoundingClientRect().width, getComputedStyle(this).color, getComputedStyle(this).translate]
      JS
    end

    def row_height(entry)
      find("##{dom_id(entry)}").evaluate_script("this.querySelector('[data-controller=clickable-row]').getBoundingClientRect().height")
    end

    def open_categories
      category_cell.find("button").click
      assert_selector "#category_dropdown [role='option']", text: "Bus"
    end

    def pick(name) = find("#category_dropdown [role='option']", text: name, match: :first).find("form button").click

    def create_bill
      due = 6.days.ago.to_date
      @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
      @user.family.recurring_transactions.create!(name: "City Water", account: @account, amount: 80, currency: "USD",
        expected_day_of_month: due.day, last_occurrence_date: 2.months.ago.to_date, next_expected_date: due, status: "active")
    end

    def hold_answer
      page.execute_script(<<~JS)
        document.addEventListener("turbo:before-fetch-request", ({ detail }) => {
          const response = new Promise((resolve) => {
            window.answer = () => resolve(fetch(detail.url, detail.fetchOptions));
          });
          detail.fetchRequest = { response };
        }, { once: true });
      JS
    end

    # The changes go by window.fetch, Turbo keeps the original one for itself.
    def hold_saves
      page.execute_script(<<~JS)
        window.realFetch ??= window.fetch;
        window.heldSaves = [];
        window.fetch = (...args) => new Promise((resolve) => {
          window.heldSaves.push(() => resolve(window.realFetch(...args)));
        });
      JS
    end

    def release_saves
      page.execute_script("window.fetch = window.realFetch; window.heldSaves.forEach((send) => send())")
    end

    def break_saves
      page.execute_script(<<~JS)
        window.realFetch ??= window.fetch;
        window.fetch = () => Promise.resolve(new Response("", { status: 500 }));
      JS
    end

    def lose_answers
      page.execute_script(<<~JS)
        window.realFetch ??= window.fetch;
        window.fetch = async (...args) => {
          await window.realFetch(...args);
          throw new TypeError("Load failed");
        };
      JS
    end
end
