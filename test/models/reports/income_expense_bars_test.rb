require "test_helper"

class Reports::IncomeExpenseBarsTest < ActiveSupport::TestCase
  setup do
    @months = %w[2025-11-01 2025-12-01 2026-01-01].map.with_index(1) do |date, i|
      { calendar_month: date.to_date, income: 100.to_d * i, expenses: 10.to_d * i, net: 90.to_d * i }
    end
  end

  test "a pair of bars a month, the last one marked and pale until it is over" do
    bars = Reports::IncomeExpenseBars.new(@months, today: "2026-01-10".to_date).as_json

    assert_equal [ "Nov 2025", "Dec 2025", "Jan 2026" ], bars.pluck(:label)
    assert_equal [ [ 100.0, 10.0 ], [ 200.0, 20.0 ], [ 300.0, 30.0 ] ], bars.map { |bar| bar.values_at(:income, :expense) }
    assert_equal [ false, false, true ], bars.pluck(:highlighted)
    assert_equal [ false, false, true ], bars.pluck(:partial)
  end

  test "a pair of bars a year for a long period" do
    bars = Reports::IncomeExpenseBars.new(@months, yearly: true, today: "2026-01-10".to_date).as_json

    assert_equal [ [ "2025", 300.0, 30.0 ], [ "2026", 300.0, 30.0 ] ], bars.map { |bar| bar.values_at(:label, :income, :expense) }
  end
end
