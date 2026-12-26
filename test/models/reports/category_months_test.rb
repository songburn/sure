require "test_helper"

class Reports::CategoryMonthsTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 12, 26)

  test "a quarter has a column a month, the current one unfinished" do
    columns = quarter

    assert columns.enough?
    assert_equal [ "Oct", "Nov", "Dec" ], columns.map(&:short_label)
    assert_equal [ true, true, false ], columns.map(&:whole)
    assert_equal [ Date.new(2026, 11, 1), Date.new(2026, 11, 30) ], [ columns.to_a[1].start, columns.to_a[1].finish ]
  end

  test "less than a quarter has no columns to compare" do
    assert_not columns(Date.new(2026, 12, 1), Date.new(2026, 12, 31)).enough?
    assert_not columns(Date.new(2026, 11, 1), Date.new(2026, 12, 31)).enough?
  end

  test "months still to come are marked, and those cut by the period are not whole" do
    ahead = Reports::MonthColumns.new(start_date: Date.new(2026, 10, 1), end_date: Date.new(2026, 12, 31), today: Date.new(2026, 10, 5))
    assert_equal [ false, true, true ], ahead.map(&:future)

    cut = columns(Date.new(2026, 8, 15), Date.new(2026, 11, 10))
    assert_equal [ false, true, true, false ], cut.map(&:whole)
    assert_equal [ Date.new(2026, 8, 15), Date.new(2026, 11, 10) ], [ cut.first.start, cut.to_a.last.finish ]
  end

  test "a long period goes by year" do
    years = Reports::MonthColumns.new(start_date: Date.new(2024, 3, 10), end_date: TODAY, yearly: true, today: TODAY)

    assert_equal %w[2024 2025 2026], years.map(&:label)
    assert_equal [ false, true, false ], years.map(&:whole)
    assert_equal [ 30, 70, 5 ], Reports::CategoryMonths.new(group({ [ 2024, 3 ] => 30, [ 2025, 1 ] => 40, [ 2025, 9 ] => 30, [ 2026, 2 ] => 5 }), years).totals
  end

  test "parts are the subcategories and what the category has of its own, largest first" do
    months = Reports::CategoryMonths.new(
      group({ [ 2026, 10 ] => 100, [ 2026, 11 ] => 60 }, "Cafe" => { [ 2026, 10 ] => 20, [ 2026, 11 ] => 60 }, "Snacks" => { [ 2026, 10 ] => 10 }), quarter
    )

    assert months.split?
    assert_equal [ "Cafe", nil, "Snacks" ], months.parts.map { |part| part.item&.dig(:category_name) }
    assert_equal [ [ 20, 60, 0 ], [ 70, 0, 0 ], [ 10, 0, 0 ] ], months.parts.map(&:values)
    assert_equal months.totals, months.parts.map(&:values).transpose.map(&:sum)
    assert_equal 50, months.share(months.parts.first)
    assert_equal 20, months.share(months.parts.first, 0)
    assert_equal 0, months.share(months.parts.first, 2)
  end

  test "a category without subcategories is one part in its own colour" do
    months = Reports::CategoryMonths.new(group({ [ 2026, 10 ] => 100 }), quarter)

    assert_not months.split?
    assert_equal [ "#056ca6" ], months.parts.map(&:color)
  end

  test "the sixth subcategory and the smaller ones share one grey segment" do
    subcategories = (1..7).to_h { |number| [ "Sub #{number}", { [ 2026, 10 ] => number * 10 } ] }
    months = Reports::CategoryMonths.new(group({ [ 2026, 10 ] => 280 }, subcategories), quarter)

    assert_equal 5, months.parts.first(5).map(&:color).uniq.size
    assert_equal [ "var(--color-gray-400)" ], months.parts.last(2).map(&:color).uniq
    assert_equal 6, months.segments(0).size
  end

  test "the average is of the finished months, and needs two of them" do
    assert_equal 80, Reports::CategoryMonths.new(group({ [ 2026, 10 ] => 100, [ 2026, 11 ] => 60, [ 2026, 12 ] => 500 }), quarter).average

    early = Reports::MonthColumns.new(start_date: Date.new(2026, 10, 1), end_date: Date.new(2026, 12, 31), today: Date.new(2026, 11, 5))
    assert_nil Reports::CategoryMonths.new(group({ [ 2026, 10 ] => 100 }), early).average
  end

  test "segments stand on one another up to the month's total" do
    months = Reports::CategoryMonths.new(group({ [ 2026, 10 ] => 100, [ 2026, 11 ] => 50 }, "Cafe" => { [ 2026, 10 ] => 75, [ 2026, 11 ] => 50 }), quarter)

    assert_equal [ [ 0.0, 75.0, false ], [ 75.0, 25.0, true ] ], months.segments(0).map { |segment| [ segment.bottom, segment.height, segment.last ] }
    assert_equal [ 50.0 ], months.segments(1).map(&:height)
    assert_empty months.segments(2)
    assert_equal [ 0, 50, 100 ], months.ticks
  end

  test "a month with more money back than spent goes below zero" do
    months = Reports::CategoryMonths.new(group({ [ 2026, 10 ] => 75, [ 2026, 11 ] => -25 }), quarter)

    assert_equal 25.0, months.position(0)
    assert_equal [ 0.0, 25.0, false ], months.segments(1).sole.then { |segment| [ segment.bottom, segment.height, segment.last ] }
    assert_includes months.ticks, 0
  end

  test "a category that cancels out still draws" do
    months = Reports::CategoryMonths.new(group({}), quarter)

    assert_equal [ 0, 0, 0 ], months.totals
    assert_equal 0, months.share(months.parts.sole)
    assert_includes months.ticks, 0
  end

  private
    def columns(start_date, end_date)
      Reports::MonthColumns.new(start_date: start_date, end_date: end_date, today: TODAY)
    end

    def quarter
      columns(Date.new(2026, 10, 1), Date.new(2026, 12, 31))
    end

    def group(months, subcategories = {})
      { category_name: "Food", category_color: "#056ca6", months: by_date(months),
        subcategories: subcategories.map { |name, amounts| { category_name: name, months: by_date(amounts) } } }
    end

    def by_date(months)
      months.to_h { |(year, month), amount| [ Date.new(year, month, 1), amount.to_d ] }
    end
end
