require "test_helper"

class Reports::DailySpendingTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @account = @family.accounts.create!(name: "Checking", currency: "USD", balance: 0, accountable: Depository.new)
    @food = @family.categories.create!(name: "Food")
  end

  test "compares the days so far with the average of the six months before" do
    # The seventh month back is not part of it.
    spend 9999, "2026-05-01"
    %w[2026-06 2026-07 2026-08 2026-09 2026-10 2026-11].each.with_index(1) do |month, i|
      spend 100 * i, "#{month}-05"
      spend 1000, "#{month}-28"
    end
    spend 400, "2026-12-03"

    december = spending("2026-12-01", today: "2026-12-10")

    assert december.in_progress?
    assert_equal Money.new(400, "USD"), december.total
    assert_equal Money.new(350, "USD"), december.normal
    assert_equal Money.new(50, "USD"), december.change
    assert_equal "2026-06-01".to_date, december.compared_months.first
    assert_equal 10, december.chart[:current].size
    assert_equal 31, december.chart[:comparisons].sole[:series].size
    assert_equal 1350, december.chart[:comparisons].sole[:series].last[:value]
  end

  test "a finished month is compared with whole months, whatever their length" do
    spend 310, "2026-01-31"
    spend 100, "2026-02-10"

    february = spending("2026-02-01", today: "2026-12-10", history_start: "2026-01-01")

    assert_not february.in_progress?
    assert_equal Money.new(310, "USD"), february.normal
    line = february.chart[:comparisons].sole[:series]
    assert_equal [ 0, 310 ], [ line[-2][:value], line[-1][:value] ]
  end

  test "a shorter month keeps its total to the end of the axis" do
    spend 280, "2026-02-28"

    march = spending("2026-03-01", today: "2026-12-10", history_start: "2026-02-01")

    assert_equal [ 0, 280, 280, 280, 280 ], march.chart[:comparisons].sole[:series].last(5).pluck(:value)
  end

  test "months from before the history do not lower the average" do
    spend 600, "2026-11-03"

    december = spending("2026-12-01", today: "2026-12-10", history_start: "2026-10-15")

    assert_equal [ "2026-11-01".to_date ], december.compared_months
    assert_equal Money.new(600, "USD"), december.normal
  end

  test "without a whole month before it there is nothing to compare with" do
    spend 20, "2026-12-03"

    december = spending("2026-12-01", today: "2026-12-10", history_start: "2026-12-03")

    assert december.any?
    assert_nil december.normal
    assert_nil december.change
    assert_empty december.chart[:comparisons]
  end

  test "money back lowers the line on its day" do
    spend 500, "2026-12-02"
    spend(-200, "2026-12-04")

    values = spending("2026-12-01", today: "2026-12-05").chart[:current].pluck(:value)

    assert_equal [ 0, 500, 500, 300, 300 ], values
  end

  test "a month with nothing in it has nothing to show" do
    assert_not spending("2026-12-01", today: "2026-12-10").any?
  end

  private
    def spending(month, today:, history_start: "2026-01-01")
      statement = IncomeStatement.new(@family)
      Reports::DailySpending.new(statement, month: month.to_date, refunds: Reports::Refunds.new(statement),
        history_start: history_start.to_date, today: today.to_date)
    end

    def spend(amount, date)
      create_transaction(account: @account, date: date, amount: amount, category: @food)
    end
end
