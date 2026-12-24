require "test_helper"

# Which dates and filters the page of operations opens with.
class TransactionsPeriodTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  NOVEMBER = { start_date: "2026-11-01", end_date: "2026-11-30" }.freeze
  DECEMBER = { start_date: "2026-12-01", end_date: "2026-12-31" }.freeze

  setup do
    travel_to Time.zone.local(2026, 12, 24, 12)
    sign_in @user = users(:family_admin)
    Entry.delete_all
    @account = accounts(:depository)
    @december = create_transaction(account: @account, name: "December bread", date: "2026-12-20", category: categories(:food_and_drink))
    @november = create_transaction(account: @account, name: "November bread", date: "2026-11-20", category: categories(:food_and_drink))
    @food = [ categories(:food_and_drink).name ]
  end

  test "opens on the current month" do
    get transactions_path

    assert_listed @december
    assert_period "December 2026"
    assert_select "[data-testid=transactions-period] a[href=?]", transactions_path(q: NOVEMBER)
  end

  test "comes back to the current month with the filters but without the dates and the search" do
    get transactions_path(q: { categories: @food, search: "bread", **NOVEMBER }), headers: from(transactions_path)
    assert_listed @december, @november

    get transactions_path
    assert_redirected_to transactions_path(q: { categories: @food, **DECEMBER })
    follow_redirect!
    assert_listed @december
  end

  test "dates in a link are the period shown" do
    get transactions_path(q: { categories: @food, **NOVEMBER })

    assert_listed @november
    assert_period "November 2026"
  end

  test "a link that names filters but no dates covers all time" do
    get transactions_path(q: { categories: @food })

    assert_listed @december, @november
    assert_period "All time"
  end

  test "a search looks through every date and gives the period back when it is over" do
    get transactions_path(q: { search: "bread", **NOVEMBER })

    assert_listed @december, @november
    assert_period "All time"
    assert_select "a[data-action='transactions-search#cancel'][href=?]", transactions_path(q: NOVEMBER)
  end

  test "a link from another page leaves the filters set here alone" do
    get transactions_path(q: { types: [ "expense" ], **DECEMBER }), headers: from(transactions_path)

    get transactions_path(q: { categories: @food, **NOVEMBER }), headers: from(reports_path)
    assert_listed @november
    # Looking around during that visit does not make its filter the person's own.
    get transactions_path(q: { categories: @food, **DECEMBER }), headers: from(transactions_path)

    get transactions_path
    assert_redirected_to transactions_path(q: { types: [ "expense" ], **DECEMBER })
  end

  test "a filter taken off is not brought back" do
    get transactions_path(q: { categories: @food, **DECEMBER }), headers: from(transactions_path)
    delete clear_filter_transactions_path(param_key: "categories", param_value: @food.first, q: { categories: @food, **DECEMBER }),
           headers: from(transactions_path)
    assert_redirected_to transactions_path(q: DECEMBER)
    get response.location, headers: from(transactions_path)

    get transactions_path
    assert_response :success
  end

  test "an empty month offers the one before it" do
    @december.destroy!
    get transactions_path

    assert_select "#transactions a[href=?]", transactions_path(q: NOVEMBER), text: "Open November 2026"
  end

  test "upcoming lists operations entered for later beside the recurring ones" do
    recurring = recurring_transactions(:netflix_subscription)
    recurring.update!(next_expected_date: "2026-12-28")
    later = create_transaction(account: @account, name: "Insurance", date: "2027-01-05")
    get transactions_path(tab: "upcoming")

    assert_listed later
    assert_select "#upcoming", text: /#{recurring.merchant.name}/
    assert_select "[data-testid=transactions-upcoming][aria-current=true][href=?]", transactions_path(q: DECEMBER)
    assert_select "#transaction-filters-button[disabled]"
  end

  test "upcoming leaves out accounts the person cannot see" do
    create_transaction(account: accounts(:investment), name: "Hidden", date: "2027-01-05")
    sign_in users(:family_member)
    visible = users(:family_member).accessible_accounts.include?(accounts(:investment))
    assert_not visible, "fixture assumption: the member has no access to this account"

    get transactions_path(tab: "upcoming")
    assert_listed
  end

  test "the filter button counts the filters, not the dates or the search" do
    get transactions_path(q: { categories: @food, types: [ "expense" ], search: "bread", **DECEMBER })

    assert_select "[data-testid=transactions-filter-count]", text: "2"
    assert_select "#transaction-search-filters li", count: 2
  end

  private
    def from(path)
      { "Referer" => "http://www.example.com#{path}" }
    end

    def assert_period(label)
      assert_select "[data-testid=transactions-period-picker] > button", text: label
    end

    def assert_listed(*entries)
      assert_response :success
      ids = css_select("#transactions turbo-frame[id^='entry_']").map { |frame| frame["id"].delete_prefix("entry_") }
      assert_equal entries.map(&:id).sort, ids.sort
    end
end
