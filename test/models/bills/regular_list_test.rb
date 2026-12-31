require "test_helper"

class Bills::RegularListTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 24, 12)
    @user = users(:family_admin)
    @family = @user.family
    @family.recurring_transactions.destroy_all
  end

  test "by date the late one comes first, then the nearest" do
    series "Rent", amount: 900, due: Date.new(2027, 1, 10)
    series "Domain", amount: 60, frequency: "annual", due: Date.new(2027, 5, 18)
    series "Power", amount: 10, due: Date.new(2026, 12, 18)
    series "Music", amount: 10, bill_type: "subscription"

    assert_equal %w[Power Music Rent Domain], names(list.payments)
    assert_equal %w[Power Music Rent Domain], names(list(sort: "nonsense").payments)
  end

  test "by cost the dearest comes first, whatever its currency and however often it comes" do
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: Date.current, rate: 2)
    series "Rent", amount: 90
    series "Insurance", amount: 95, frequency: "annual"
    series "Server", amount: 50, currency: "EUR"

    assert_equal %w[Server Insurance Rent], names(list(sort: "amount").payments)
  end

  test "a paid one moves to its next date" do
    pay series("Internet", amount: 10, due: Date.new(2026, 12, 5))

    assert_equal Date.new(2027, 1, 5), list.payments.sole.date
  end

  test "paused and finished ones stand apart and cost nothing" do
    series "Rent", amount: 900
    series "Domain", amount: 120, frequency: "annual"
    series "Gym", amount: 30, status: "inactive"
    series "Dismissed", amount: 5, status: "ended"

    assert_equal %w[Domain Rent], names(list.payments).sort
    assert_equal [ "Gym" ], list.paused.map(&:name)
    assert_equal [ "Dismissed" ], list.finished.map(&:name)
    assert_equal 910, list.monthly_total.money.amount.round(2)
    assert_equal list.monthly_total.money * 12, list.yearly
  end

  test "transfers are listed, of those only a debt payment costs something" do
    series "Card", amount: 100, destination_account: accounts(:credit_card), bill_type: "transfer"
    series "Savings", amount: 200, destination_account: accounts(:investment), bill_type: "transfer"

    assert_equal %w[Card Savings], names(list.payments)
    assert_equal Money.new(100, "USD"), list.monthly_total.money
  end

  test "a single payment that is settled counts as finished" do
    once = series "Deposit", amount: 50, frequency: "once"
    assert_equal [ "Deposit" ], names(list.payments)

    pay once
    assert_empty list.payments
    assert_equal [ "Deposit" ], list.finished.map(&:name)
  end

  test "income and suggestions stay out" do
    series "Pay", amount: -900, bill_type: "income"
    series "Maybe", amount: 9, status: "suggested"

    assert_predicate list, :none?
    assert_empty list.finished
  end

  private
    def list(**options)
      Bills::RegularList.new(@user, **options)
    end

    def names(payments)
      payments.map { |payment| payment.series.name }
    end

    def pay(series)
      RecurringTransaction::Allocator.new(series.recurring_occurrences.order(:due_on).first).mark_paid!(paid_on: Date.current)
      series
    end

    def series(name, amount:, due: Date.new(2026, 12, 28), frequency: nil, **attributes)
      record = @family.recurring_transactions.new({
        name: name, account: accounts(:depository), amount: amount, currency: "USD", dedup_scope: name,
        expected_day_of_month: due.day, anchor_date: due, last_occurrence_date: due, next_expected_date: due,
        status: "active", manual: true
      }.merge(attributes))
      RecurringTransaction::FrequencyPreset.apply(record, preset: frequency, day_of_month: due.day, month_of_year: due.month, once_on: due) if frequency
      record.save!
      record
    end
end
