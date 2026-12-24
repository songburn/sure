require "test_helper"

class Transactions::PeriodsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:family_admin)
    travel_to Date.new(2026, 12, 24)
  end

  test "shows the months of another year and keeps the filters" do
    get period_transactions_url(year: 2025, tab: "monthly", q: { categories: [ "Food" ], start_date: "2026-12-01", end_date: "2026-12-31" })

    assert_response :success
    assert_select "turbo-frame#transactions_period_picker" do
      assert_select "a[data-turbo-frame='operations'][href=?]",
                    transactions_path(q: { categories: [ "Food" ], start_date: "2025-03-01", end_date: "2025-03-31" })
      assert_select "a[aria-current='true']", count: 0
    end
  end

  test "months and years ahead cannot be opened" do
    travel_to Date.new(2026, 11, 10)
    get period_transactions_url(year: 2030)

    assert_response :success
    assert_select "a[href*='2026-11-01']"
    assert_select "a[href*='2026-12-01']", count: 0
    assert_select "a[href*='2027']", count: 0
  end

  test "requires authentication" do
    reset!
    get period_transactions_url
    assert_redirected_to new_session_url
  end
end
