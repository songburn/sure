require "application_system_test_case"
require "support/phone_browser"

class OperationsListTest < ApplicationSystemTestCase
  include PhoneBrowser, EntriesTestHelper

  setup do
    skip "needs Chrome DevTools" unless devtools?

    @user = users(:empty)
    @user.update!(locale: "en")
    @account = @user.family.accounts.create!(name: "Card", balance: 0, currency: "USD", accountable: Depository.new)
    @user.update!(default_account: @account)
    # Two a day for all of last month and the one before.
    @last_month = Date.current.beginning_of_month << 1
    ((@last_month << 1)...Date.current.beginning_of_month).each do |date|
      2.times { |i| create_transaction(account: @account, date: date, amount: 10 + i, name: "#{date} no. #{i}") }
    end

    start_phone user_agent: IPHONE
    sign_in @user
    visit transactions_path(period: "all_time")
    assert_selector "[id^=entry-group-]:not([id$=totals])", count: 10
  end

  teardown do
    stop_phone if devtools?
  end

  test "the list goes on as it is scrolled, before its end is seen" do
    sleep 0.5
    assert_equal 10, days.size, "nothing more is loaded until somebody scrolls"

    scroll_to_end 700
    assert_eventually { days.size == 35 }
    assert_operator distance_to_end, :>, 844
    # Asked in one step: the end of the list may be replaced between finding it and looking at it.
    until page.evaluate_script("!document.getElementById('transactions-more')")
      scroll_to_end
      sleep 0.1
    end
    assert_equal (Date.current.beginning_of_month - (@last_month << 1)).to_i, days.size
    assert_equal days, days.uniq.sort.reverse
  end

  test "until the scripts have measured the window, the page is no taller than it" do
    # The one that measures never comes, as if it were the last to load.
    cdp "Network.setCacheDisabled", cacheDisabled: true
    cdp "Network.setBlockedURLs", urls: [ "*viewport_controller*" ]
    visit transactions_path(period: "all_time")
    assert_selector "[id^=entry-group-]:not([id$=totals])", minimum: 10
    sleep 0.5

    assert_empty page.evaluate_script("document.documentElement.style.getPropertyValue('--app-height')")
    assert_operator page.evaluate_script("document.getElementById('main').clientHeight"), :<, 844
    assert_equal 10, days.size, "the end of the list is not in sight"
  ensure
    cdp "Network.setBlockedURLs", urls: []
    cdp "Network.setCacheDisabled", cacheDisabled: false
  end

  test "without a connection the list offers to try again" do
    offline
    scroll_to_end
    assert_text "Couldn't load more transactions."
    online
    within("#transactions-more") { click_on "Try again" } if page.has_css?("#transactions-more [data-endless-list-target=failed]", wait: 0)
    assert_eventually { days.size >= 35 }
  end

  test "deleting an operation far down leaves the list where it was" do
    scroll_to_end
    assert_eventually { days.size == 35 }
    entry = @account.entries.find_by!(date: Date.current.beginning_of_month - 25, amount: 10)
    page.execute_script("document.getElementById(arguments[0]).scrollIntoView({ block: 'center' })", "entry-group-#{entry.date}")
    before = top_of(entry.date)

    page.execute_script("window.samePage = true")
    entry.destroy!
    page.execute_script("import('utils/instant_saves').then((saves) => saves.refreshPage())")

    assert_no_text entry.name
    assert_operator days.size, :>=, 35
    assert_in_delta before, top_of(entry.date), 60
    assert page.evaluate_script("window.samePage"), "only the list is replaced"
  end

  test "another month changes the list alone, and Back returns" do
    visit transactions_path(q: { start_date: @last_month, end_date: @last_month.end_of_month })
    page.execute_script("document.querySelector('nav[aria-label], nav').dataset.mark = 'kept'")
    bodies = count_full_pages

    find("[data-testid=transactions-period] a[aria-label]", match: :first).click
    assert_text (@last_month << 1).strftime("%B %Y")
    assert_no_selector "#entry-group-#{@last_month}"
    assert_equal (@last_month << 1).iso8601, shown_period
    find("[data-testid=transactions-period] a[aria-label]", match: :first).click
    assert_text (@last_month << 2).strftime("%B %Y")
    assert_equal bodies, count_full_pages
    assert_selector "[data-mark=kept]"

    # Turbo notes the new address a moment after the list has changed.
    assert_eventually { page.evaluate_script("Turbo.session.view.lastRenderedLocation.href === location.href") }
    page.go_back
    assert_text (@last_month << 1).strftime("%B %Y")
    assert_selector "#entry-group-#{(@last_month << 1).end_of_month}"
    page.go_back
    assert_text @last_month.strftime("%B %Y")
    assert_selector "#entry-group-#{@last_month.end_of_month}"
    page.go_forward
    assert_text (@last_month << 1).strftime("%B %Y")
  end

  test "a refresh of the list adds nothing to the history" do
    length = page.evaluate_script("history.length")
    entry = create_transaction(account: @account, date: Date.current, amount: 7, name: "Fresh one")
    page.execute_script("import('utils/instant_saves').then((saves) => saves.refreshPage())")

    assert_text entry.name
    assert_equal length, page.evaluate_script("history.length")
  end

  test "rows loaded later can be selected too" do
    find("#toggle-checkboxes-button").click
    scroll_to_end
    assert_eventually { days.size == 35 }
    entry = @account.entries.find_by!(date: Date.current.beginning_of_month - 25, amount: 10)
    page.execute_script("document.getElementById(arguments[0]).scrollIntoView({ block: 'center' })", "entry-group-#{entry.date}")
    within("#entry-group-#{entry.date}") { all("input[type=checkbox]").first.click }
    assert_text "2 transactions selected"
  end

  private
    def days
      page.evaluate_script("[...document.querySelectorAll('[data-bulk-select-target=group]')].map((day) => day.id.slice(12))")
    end

    def scroll_to_end(short_of = 0)
      page.execute_script("const m = document.getElementById('main'); m.scrollTop = m.scrollHeight - m.clientHeight - arguments[0]", short_of)
    end

    def distance_to_end = page.evaluate_script("(() => { const m = document.getElementById('main'); return m.scrollHeight - m.scrollTop - m.clientHeight })()")

    def top_of(date) = page.evaluate_script("document.getElementById('entry-group-#{date}').getBoundingClientRect().top")

    def shown_period = Rack::Utils.parse_nested_query(URI(current_url).query).dig("q", "start_date")

    def count_full_pages = page.evaluate_script("performance.getEntriesByType('navigation').length + performance.timeOrigin")
end
