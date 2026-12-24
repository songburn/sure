require "application_system_test_case"
require "support/phone_browser"

class TapFeedbackTest < ApplicationSystemTestCase
  include PhoneBrowser

  setup do
    skip "needs Chrome DevTools" unless devtools?

    @user = users(:family_admin)
    @user.update!(locale: "en")
    @entry = accounts(:depository).entries.create!(name: "Cafe on the corner", date: Date.current, amount: 5, currency: "USD",
      entryable: Transaction.new(category: categories(:food_and_drink)))

    start_phone
    sign_in @user
    visit transactions_path
    assert_text @entry.name
  end

  teardown do
    stop_phone if devtools?
  end

  test "the tapped tab is the current one before the page arrives" do
    hold_requests
    within(bottom_bar) { click_on "Reports" }

    assert_equal reports_path, current_tab
    assert_current_path transactions_path, ignore_query: true

    release_requests
    assert_current_path reports_path
    assert_equal reports_path, current_tab
  end

  test "going back shows the tab of that page" do
    within(bottom_bar) { click_on "Reports" }
    assert_current_path reports_path
    assert_selector "h1", text: "Reports"
    page.go_back

    assert_current_path transactions_path, ignore_query: true
    assert_equal transactions_path, current_tab
    assert_no_selector "[data-nav-left], [data-nav-taken], [data-waiting]", visible: :all
  end

  test "a tapped operation stays marked until its window opens" do
    hold_requests
    click_on @entry.name
    assert_selector "a[data-waiting]", text: @entry.name

    release_requests
    assert_selector "dialog[open]"
    assert_no_selector "a[data-waiting]", visible: :all
  end

  test "an edit that did not reach the server says so and is saved by trying again" do
    click_on @entry.name
    assert_selector "dialog[open]"
    offline
    rename_to "Bakery"

    within "dialog[open]" do
      assert_text "Not saved: no connection to the server."
      assert_field "entry[name]", with: "Bakery"
      online
      click_on "Try again"
      assert_no_text "Not saved"
    end
    assert_eventually { @entry.reload.name == "Bakery" }
  end

  test "saving another field leaves the message about the unsaved one" do
    click_on @entry.name
    assert_selector "dialog[open]"
    offline
    rename_to "Bakery"
    assert_text "Not saved: no connection to the server."

    online
    change_date_to 1.day.ago.to_date
    assert_eventually { @entry.reload.date == 1.day.ago.to_date }
    assert_text "Not saved: no connection to the server."
    assert_equal "Cafe on the corner", @entry.reload.name

    click_on "Try again"
    assert_eventually { @entry.reload.name == "Bakery" }
    assert_no_text "Not saved"
  end

  test "trying again saves every field that was not saved" do
    click_on @entry.name
    assert_selector "dialog[open]"
    offline
    rename_to "Bakery"
    assert_text "Not saved: no connection to the server."
    change_date_to 1.day.ago.to_date
    sleep 1

    online
    click_on "Try again"
    assert_eventually { @entry.reload.name == "Bakery" && @entry.date == 1.day.ago.to_date }
    assert_no_text "Not saved"
  end

  test "an error of the server leaves the form with what was typed" do
    click_on @entry.name
    assert_selector "dialog[open]"
    answer_with "new Response('<h1>Bad gateway</h1>', { status: 502, headers: { 'Content-Type': 'text/html' } })"
    rename_to "Bakery"

    within "dialog[open]" do
      assert_text "Not saved: the server answered with an error."
      assert_field "entry[name]", with: "Bakery"
      assert_no_text "Content missing"
    end
  end

  test "an expired sign-in offers to sign in" do
    click_on @entry.name
    assert_selector "dialog[open]"
    offline
    # What Cloudflare Access answers once its session is over.
    page.execute_script("window.fetch = async () => new Response('', { status: 401 })")
    rename_to "Bakery"

    within "dialog[open]" do
      assert_text "Not saved: your sign-in has expired."
      assert_button "Sign in"
      assert_no_button "Try again"
    end
  end

  test "an operation that did not open can be tapped again" do
    offline
    click_on @entry.name
    assert_text "Couldn't open it: no connection to the server."
    assert_no_selector "a[data-waiting]", visible: :all

    online
    click_on @entry.name
    assert_selector "dialog[open]"
    assert_no_text "Couldn't open it"
  end

  test "closing the message leaves the window open" do
    click_on @entry.name
    assert_selector "dialog[open]"
    offline
    rename_to "Bakery"

    within("#connection-error-toast") { find("[aria-label='Close']").click }
    assert_no_selector "#connection-error-toast"
    assert_selector "dialog[open]"
  end

  private
    def bottom_bar = find("nav[data-viewport-target='bottomNav']")

    def current_tab
      URI(bottom_bar.find("[aria-current=page]")[:href]).path
    end

    def rename_to(name)
      field = find("dialog[open] [name='entry[name]']")
      field.set(name)
      field.send_keys(:tab)
    end

    def change_date_to(date)
      find("dialog[open] [name='entry[date]']").execute_script(<<~JS, date.iso8601)
        this.value = arguments[0];
        for (const name of ["input", "change", "blur"]) this.dispatchEvent(new Event(name, { bubbles: true }));
      JS
    end

    def answer_with(response)
      page.execute_script(<<~JS)
        document.addEventListener("turbo:before-fetch-request", (event) => {
          event.detail.fetchRequest = { response: Promise.resolve(#{response}) };
        });
      JS
    end
end
