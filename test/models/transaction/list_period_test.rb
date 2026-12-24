require "test_helper"

class Transaction::ListPeriodTest < ActiveSupport::TestCase
  setup { travel_to Date.new(2026, 12, 24) }

  test "the kind of period is read from its dates" do
    {
      %w[2026-11-01 2026-11-30] => :monthly,
      %w[2026-10-01 2026-12-31] => :quarterly,
      %w[2025-01-01 2025-12-31] => :yearly,
      %w[2026-11-02 2026-11-30] => :custom,
      %w[2026-07-01 2026-12-31] => :custom,
      [ "2026-11-01", nil ] => :custom,
      [ nil, nil ] => :all_time
    }.each do |dates, type|
      assert_equal type, Transaction::ListPeriod.parse(*dates).type, dates.inspect
    end
  end

  test "a period that ends today is the current one so far" do
    assert_equal :monthly, Transaction::ListPeriod.parse("2026-12-01", "2026-12-24").type
    assert_equal :yearly, Transaction::ListPeriod.parse("2026-01-01", "2026-12-24").type
    assert_equal :custom, Transaction::ListPeriod.parse("2026-12-01", "2026-12-23").type
  end

  test "steps to its neighbours and stops at the current period" do
    january = Transaction::ListPeriod.parse("2026-01-01", "2026-01-31")
    assert_equal({ "start_date" => "2025-12-01", "end_date" => "2025-12-31" }, january.previous.to_filters)
    assert_equal({ "start_date" => "2026-02-01", "end_date" => "2026-02-28" }, january.next.to_filters)

    assert_nil Transaction::ListPeriod.current_month.next
    assert_nil Transaction::ListPeriod.all_time.previous
    assert_nil Transaction::ListPeriod.parse("2026-11-02", "2026-11-10").previous
  end

  test "reads what a URL may carry" do
    assert_equal Transaction::ListPeriod.parse("2026-11-01", "2026-11-30"), Transaction::ListPeriod.parse("2026-11-30", "2026-11-01")
    assert Transaction::ListPeriod.parse("garbage", "").all_time?
  end

  test "offers nine years around the one shown, up to the current one" do
    assert_equal (2018..2026).to_a, Transaction::ListPeriod.current_month.years
    assert_equal (2006..2014).to_a, Transaction::ListPeriod.parse("2010-01-01", "2010-12-31").years
  end
end
