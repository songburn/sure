require "test_helper"

class PeriodSelectionTest < ActiveSupport::TestCase
  setup { travel_to Date.new(2026, 12, 24) }

  test "a month in progress ends with the month and is charted up to today" do
    selection = PeriodSelection.new(:monthly)

    assert_equal [ Date.new(2026, 12, 1), Date.new(2026, 12, 31) ], [ selection.start_date, selection.end_date ]
    assert_equal Date.new(2026, 12, 1)..Date.current, selection.period.date_range
    assert selection.latest?
    assert_nil selection.next
  end

  test "any day of a period stands for the whole of it" do
    assert_dates "2026-05-01", "2026-05-31", PeriodSelection.new(:monthly, start_date: Date.new(2026, 5, 17))
    assert_dates "2026-04-01", "2026-06-30", PeriodSelection.new(:quarterly, start_date: Date.new(2026, 5, 17))
    assert_dates "2025-01-01", "2025-12-31", PeriodSelection.new(:ytd, start_date: Date.new(2025, 5, 17))
    assert_dates "2025-05-01", "2025-10-31", PeriodSelection.new(:last_6_months, start_date: Date.new(2025, 5, 17))
  end

  test "a period that has not begun gives way to the current one" do
    PeriodSelection::MONTHS.each_key do |type|
      assert_equal PeriodSelection.new(type), PeriodSelection.new(type, start_date: Date.new(2027, 3, 1))
    end
  end

  test "steps back and forth land on neighbours" do
    PeriodSelection::MONTHS.each_key do |type|
      current = PeriodSelection.new(type)

      assert_equal current.start_date - 1.day, current.previous.end_date, type
      assert_equal current, current.previous.next, type
      assert_not current.previous.latest?, type
    end
  end

  test "only the current period goes without a date" do
    assert_equal({ period_type: :quarterly }, PeriodSelection.new(:quarterly).to_params)
    assert_equal({ period_type: :monthly, start_date: "2026-11-01" }, PeriodSelection.new(:monthly).previous.to_params)
  end

  test "all time starts with the first day there is something to show" do
    selection = PeriodSelection.new(:all_time, history_start: -> { Date.new(2024, 3, 5) })

    assert_equal "all_time", selection.period.key
    assert_equal Date.new(2024, 3, 5), selection.period.start_date
    assert_not selection.steps?
  end

  test "dates picked by hand are put in order and kept out of the future" do
    assert_dates "2026-02-01", "2026-03-01",
      PeriodSelection.new(:custom, start_date: Date.new(2026, 3, 1), end_date: Date.new(2026, 2, 1))

    ahead = PeriodSelection.new(:custom, start_date: Date.new(2027, 2, 1), end_date: Date.new(2027, 3, 1))
    assert_equal Date.current..Date.current, ahead.period.date_range
  end

  test "dates picked by hand start from the ones shown" do
    assert_dates "2026-11-01", "2026-11-30", PeriodSelection.new(:monthly).previous.as(:custom)
    assert_dates "2026-12-01", "2026-12-24", PeriodSelection.new(:monthly).as(:custom)
    assert_equal PeriodSelection.new(:ytd), PeriodSelection.new(:monthly).previous.as(:ytd)
  end

  test "remembers the kind, but not dates picked by hand" do
    user = users(:family_admin)
    user.update!(default_period: "last_365_days")
    assert_equal :last_12_months, PeriodSelection.remembered_type(user)

    PeriodSelection.remember(user, :quarterly)
    PeriodSelection.remember(user, :custom)

    assert_equal :quarterly, PeriodSelection.remembered_type(user.reload)
    assert_equal "last_365_days", user.default_period
  end

  private
    def assert_dates(from, to, selection)
      assert_equal [ from, to ], [ selection.start_date.iso8601, selection.end_date.iso8601 ]
    end
end
