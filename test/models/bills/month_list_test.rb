require "test_helper"

class Bills::MonthListTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 24, 12)
    @user = users(:family_admin)
    @family = @user.family
    @family.recurring_transactions.destroy_all
  end

  test "the current month lists what is owed, late payments first, and carries unpaid ones over" do
    bill "Gym", due: Date.new(2026, 12, 30)
    late = bill "Power", due: Date.new(2026, 12, 18)
    bill "Water", due: Date.new(2026, 12, 23) # a day late is still within the grace period
    unpaid = bill "Old", due: Date.new(2026, 12, 28)
    unpaid.recurring_occurrences.create!(family: @family, original_due_on: Date.new(2026, 11, 28), due_on: Date.new(2026, 11, 28), currency: "USD")

    list = Bills::MonthList.new(@user)

    assert_equal [ "Old", "Power", "Water", "Old", "Gym" ], names(list.owed)
    assert_equal Money.new(50, "USD"), list.owed_total.money
    assert list.owed.second.overdue?, late.name
  end

  test "an unpaid payment shows in its own past month too, without the ones before it" do
    series = bill "Old", due: Date.new(2026, 12, 28)
    [ 10, 11 ].each { |month| series.recurring_occurrences.create!(family: @family, original_due_on: Date.new(2026, month, 28), due_on: Date.new(2026, month, 28), currency: "USD") }

    list = Bills::MonthList.new(@user, month: "2026-11")

    assert_equal [ Date.new(2026, 11, 28) ], list.owed.map(&:due_on)
    assert_equal Date.new(2026, 10, 1), list.previous_month
    assert_nil Bills::MonthList.new(@user, month: "2026-10").previous_month
  end

  test "a payment made early is paid in the month it is due" do
    series = bill "Rent", due: Date.new(2027, 1, 5)
    pay series.recurring_occurrences.order(:due_on).first, on: Date.new(2026, 12, 24)

    assert_empty Bills::MonthList.new(@user).paid
    january = Bills::MonthList.new(@user, month: "2027-01")
    assert_equal [ "Rent" ], names(january.paid)
    assert_empty january.owed
    assert_equal Date.new(2026, 12, 24), january.paid_on(january.paid.first)
  end

  test "a payment snoozed past the month's end moves to the next month" do
    series = bill "Phone", due: Date.new(2026, 12, 26)
    series.recurring_occurrences.order(:due_on).first.snooze!(Date.new(2027, 1, 2))

    assert_empty Bills::MonthList.new(@user).owed
    assert_includes Bills::MonthList.new(@user, month: "2027-01").owed.map(&:effective_due_on), Date.new(2027, 1, 2)
  end

  test "paid ones come newest first and add up to what was really paid" do
    first = bill "First", due: Date.new(2026, 12, 2)
    second = bill "Second", due: Date.new(2026, 12, 10)
    pay first.recurring_occurrences.order(:due_on).first, on: Date.new(2026, 12, 2), amount: 12
    pay second.recurring_occurrences.order(:due_on).first, on: Date.new(2026, 12, 10)

    list = Bills::MonthList.new(@user)

    assert_equal [ "Second", "First" ], names(list.paid)
    assert_equal Money.new(22, "USD"), list.paid_total.money
  end

  test "a partly paid one owes the rest" do
    series = bill "Rent", due: Date.new(2026, 12, 28), amount: 100
    RecurringTransaction::Allocator.new(series.recurring_occurrences.order(:due_on).first).allocate!(amount: 40)

    assert_equal Money.new(60, "USD"), Bills::MonthList.new(@user).owed_total.money
  end

  test "a skipped payment is neither owed nor paid but stays within reach" do
    series = bill "Gym", due: Date.new(2026, 12, 28)
    series.recurring_occurrences.order(:due_on).first.skip!

    list = Bills::MonthList.new(@user)

    assert_empty list.owed
    assert_empty list.paid
    assert_equal [ "Gym" ], names(list.passed_over)
  end

  test "a paused bill owes nothing" do
    bill("Gym", due: Date.new(2026, 12, 18)).update!(status: "inactive")

    assert_predicate Bills::MonthList.new(@user), :empty?
  end

  test "rare payments ahead are listed until their own month, monthly ones are not" do
    bill "Rent", due: Date.new(2027, 1, 8)
    bill "Insurance", due: Date.new(2027, 2, 2), frequency: "annual"
    bill "Tax", due: Date.new(2026, 12, 28), frequency: "quarterly"

    list = Bills::MonthList.new(@user)

    assert_equal [ "Insurance" ], names(list.rare_ahead)
    assert_equal [ "Tax" ], names(list.owed)
    february = Bills::MonthList.new(@user, month: "2027-02")
    assert_empty february.rare_ahead
    assert_includes names(february.owed), "Insurance"
  end

  test "a month beyond the generated ones fills itself, up to the last month offered" do
    bill "Rent", due: Date.new(2026, 12, 28)

    assert_equal [ Date.new(2027, 10, 28) ], Bills::MonthList.new(@user, month: "2027-10").owed.map(&:due_on)
    last = Bills::MonthList.new(@user, month: "2035-01")
    assert_equal Date.new(2028, 1, 1), last.month
    assert_nil last.next_month
  end

  test "an unreadable month is the current one" do
    [ nil, "", "soon", "2026-13" ].each do |value|
      assert_predicate Bills::MonthList.new(@user, month: value), :current?
    end
  end

  test "an amount without an exchange rate is left out and counted" do
    bill "Rent", due: Date.new(2026, 12, 28)
    bill "Abroad", due: Date.new(2026, 12, 29), currency: "XAF"
    Money.any_instance.stubs(:exchange_to).with { |currency| currency == "USD" }.returns(Money.new(10, "USD")).then.raises(Money::ConversionError.new(from_currency: "XAF", to_currency: "USD", date: Date.current))

    total = Bills::MonthList.new(@user).owed_total

    assert_equal 1, total.unconvertible
    assert_equal Money.new(10, "USD"), total.money
  end

  test "income and other families' bills stay out" do
    bill("Pay", due: Date.new(2026, 12, 28), amount: -10).update!(bill_type: "income")

    assert_predicate Bills::MonthList.new(@user), :empty?
  end

  private
    def names(occurrences) = occurrences.map { |occurrence| occurrence.recurring_transaction.display_name }

    def bill(name, due:, amount: 10, currency: "USD", frequency: nil)
      series = @family.recurring_transactions.new(
        name: name, account: accounts(:depository), amount: amount, currency: currency, dedup_scope: name,
        expected_day_of_month: due.day, anchor_date: due, last_occurrence_date: due, next_expected_date: due,
        status: "active", manual: true
      )
      RecurringTransaction::FrequencyPreset.apply(series, preset: frequency, day_of_month: due.day, month_of_year: due.month) if frequency
      series.save!
      series
    end

    def pay(occurrence, on:, amount: nil)
      RecurringTransaction::Allocator.new(occurrence).then { |allocator| amount ? allocator.allocate!(amount: amount, paid_on: on) : allocator.mark_paid!(paid_on: on) }
    end
end
