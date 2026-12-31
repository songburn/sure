require "test_helper"

class Bills::PaymentWindowTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 31, 12)
    @user = users(:family_admin)
    @family = @user.family
    @family.recurring_transactions.destroy_all
    @account = accounts(:depository)
  end

  test "one that records itself asks nothing of a person until it is late" do
    series = bill due: Date.new(2027, 1, 3), auto_record: true
    assert_predicate window(series).next_payment, :records_itself?
    assert_not window(series).payable?

    travel_to Time.zone.local(2027, 1, 20, 12)
    assert_not window(series).next_payment.records_itself?
    assert_predicate window(series), :payable?
  end

  test "one recorded by itself has nothing to take back" do
    series = bill due: Date.new(2026, 12, 31), auto_record: true
    entry = RecurringTransaction::AutoRecorder.new(@family).run!.sole
    assert_equal entry, window(series).payments.sole.entry

    closed = series.recurring_occurrences.closed.sole
    assert_nil window(series).undoable
    assert_not window(series).payable?
    RecurringTransaction::ManualPayment.new(closed, user: @user).undo!
    assert_predicate closed.reload, :paid?
  end

  test "after an answer the next payment waits, and the answer can be taken back until it is due" do
    series = bill due: Date.new(2026, 12, 27)
    assert_predicate window(series), :payable?

    closed = window(series).occurrence
    window(series).manual_payment.pay!
    assert_equal closed, window(series).undoable
    assert_equal Date.new(2027, 1, 27), window(series).next_payment.date
    assert_not window(series).payable?

    travel_to Time.zone.local(2027, 1, 27, 12)
    assert_nil window(series).undoable
    assert_predicate window(series), :payable?
  end

  test "with two late ones the wrong tap can be taken back for a day, beside the next button" do
    series = bill due: Date.new(2026, 11, 20)
    RecurringTransaction::OccurrenceGenerator.new(series).backfill!(from: Date.new(2026, 11, 1))
    window(series).manual_payment.pay!

    assert_equal Date.new(2026, 12, 20), window(series).next_payment.date
    assert_predicate window(series), :undoable
    assert_predicate window(series), :payable?

    travel 2.days
    assert_nil window(series).undoable
  end

  test "an amount corrected in the operation is the one that was paid" do
    series = bill due: Date.new(2026, 12, 27)
    window(series).manual_payment.pay!
    series.recurring_occurrences.closed.sole.allocations.sole.entry.update!(amount: 260)

    assert_equal Money.new(260, "USD"), window(series).amount_of(window(series).payments.sole)
    assert_equal Money.new(260, "USD"), window(series).year_total
  end

  test "the curve needs three payments that were not all the same" do
    series = bill due: Date.new(2026, 9, 27), amount: 80
    pay = ->(amount, month) { RecurringTransaction::Allocator.new(window(series).occurrence).allocate!(amount: amount, paid_on: Date.new(2026, month, 27)) }

    [ 8, 9, 10 ].each { |month| pay.("80", month) }
    assert_nil window(series).curve

    pay.("78", 11)
    assert_equal [ 80, 80, 80, 78 ], window(series).curve.map(&:last)
  end

  test "a cycle of another payment is not taken for its own" do
    stranger = bill(name: "Gym", due: Date.new(2026, 12, 29)).recurring_occurrences.first
    series = bill due: Date.new(2026, 12, 27)

    assert_equal series, Bills::PaymentWindow.new(series, user: @user, occurrence_id: stranger.id).occurrence.recurring_transaction
  end

  private
    def window(series)
      Bills::PaymentWindow.new(RecurringTransaction.find(series.id), user: @user)
    end

    def bill(due:, name: "Garage rent", **attributes)
      @family.recurring_transactions.create!({
        name: name, account: @account, amount: 250, currency: "USD", expected_day_of_month: due.day, dedup_scope: name,
        anchor_date: due, last_occurrence_date: due, next_expected_date: due, status: "active", manual: true
      }.merge(attributes))
    end
end
