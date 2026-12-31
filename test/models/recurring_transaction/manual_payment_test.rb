require "test_helper"

class RecurringTransaction::ManualPaymentTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 31, 12)
    @user = users(:family_admin)
    @family = @user.family
    @family.recurring_transactions.destroy_all
    @account = accounts(:depository)
    @category = @family.categories.create!(name: "Garage")
  end

  test "paid writes the operation today, with the bill's name, amount and category" do
    occurrence = late(bill(category: @category))

    assert_difference -> { @account.entries.count }, 1 do
      payment(occurrence).pay!
      payment(occurrence).pay! # an answer sent twice
    end

    entry = recorded
    assert_equal [ "Garage rent", Date.current, 250, "USD", @category ],
      [ entry.name, entry.date, entry.amount, entry.currency, entry.entryable.category ]
    assert_predicate occurrence.reload, :paid?
    assert_equal entry, occurrence.allocations.sole.entry
  end

  test "undo deletes the operation it wrote and leaves the payment as it was" do
    occurrence = late(bill)
    payment(occurrence).pay!
    assert_predicate payment(occurrence), :undoable?

    assert_difference -> { @account.entries.count }, -1 do
      payment(occurrence).undo!
      payment(occurrence).undo!
    end

    occurrence.reload
    assert_predicate occurrence, :scheduled?
    assert_empty occurrence.allocations
    assert_nil occurrence.expected_amount, "it follows the bill's price again"
  end

  test "undo keeps an amount given to this payment alone" do
    occurrence = late(bill)
    occurrence.override_amount!(300)

    payment(occurrence).pay!
    assert_equal 300, recorded.amount
    payment(occurrence).undo!

    assert_equal 300, occurrence.reload.expected_amount
  end

  test "paid writes only what is still missing, and undo leaves the rest linked" do
    occurrence = late(bill)
    part = entry(100)
    RecurringTransaction::Allocator.new(occurrence).allocate!(entry: part, source: "auto_matched")
    assert_predicate occurrence.reload, :scheduled?

    payment(occurrence).pay!
    assert_equal 150, recorded.amount
    assert_predicate occurrence.reload, :paid?

    payment(occurrence).undo!
    assert_predicate occurrence.reload, :scheduled?
    assert_equal part, occurrence.allocations.sole.entry
  end

  test "a transfer between own accounts is only marked, and no operation is written" do
    occurrence = late(bill(destination_account: accounts(:credit_card), bill_type: "transfer"))
    assert_not payment(occurrence).writes_entry?

    assert_no_difference -> { Entry.count } do
      payment(occurrence).pay!
      assert_predicate occurrence.reload, :paid?
      payment(occurrence).undo!
    end

    assert_predicate occurrence.reload, :scheduled?
    assert_empty occurrence.allocations
  end

  test "a bill without an account is written to the account the person adds operations to" do
    @user.update!(default_account: @account)
    occurrence = late(bill(account: nil))

    assert_difference(-> { @account.entries.count }, 1) { payment(occurrence).pay! }
  end

  test "a skipped payment comes back" do
    occurrence = late(bill)

    payment(occurrence).skip!
    assert_predicate occurrence.reload, :skipped?

    payment(occurrence).undo!
    assert_predicate occurrence.reload, :scheduled?
    assert_nil occurrence.expected_amount
  end

  test "an operation said to be the payment closes it, even when it is much cheaper" do
    occurrence = late(bill)
    suggestion = suggest(occurrence, entry(120))

    payment(occurrence).accept!(suggestion, categorize: false)

    assert_predicate occurrence.reload, :paid?
    assert_predicate suggestion.reload, :allocation_confirmed?
  end

  test "undoing that asks the question again and never deletes the operation" do
    occurrence = late(bill)
    suggestion = suggest(occurrence, entry(236))
    payment(occurrence).accept!(suggestion, categorize: false)

    assert_no_difference -> { Entry.count } do
      payment(occurrence).undo!
    end

    assert_predicate occurrence.reload, :scheduled?
    assert_predicate suggestion.reload, :allocation_suggested?
  end

  test "what the app linked by itself is not a person's to undo here" do
    occurrence = late(bill)
    RecurringTransaction::Allocator.new(occurrence).allocate!(entry: entry(250), source: "auto_matched")
    assert_predicate occurrence.reload, :paid?

    assert_not payment(occurrence).undoable?
    payment(occurrence).undo!
    assert_predicate occurrence.reload, :paid?
  end

  private
    def payment(occurrence)
      RecurringTransaction::ManualPayment.new(RecurringOccurrence.find(occurrence.id), user: @user)
    end

    def recorded
      @account.entries.find_by!(name: "Garage rent")
    end

    def late(series)
      series.recurring_occurrences.order(:due_on).first
    end

    def entry(amount)
      @account.entries.create!(date: Date.new(2026, 12, 28), amount: amount, currency: "USD", name: "GARAGE LTD", entryable: Transaction.new)
    end

    def suggest(occurrence, entry)
      RecurringTransaction::Allocator.new(occurrence).allocate_matched!(entry: entry, state: "suggested", confidence: 0.7, signals: { name: 0.35 })
      occurrence.allocations.suggested.sole
    end

    def bill(**attributes)
      due = Date.new(2026, 12, 27)
      @family.recurring_transactions.create!({
        name: "Garage rent", account: @account, amount: 250, currency: "USD", expected_day_of_month: 27,
        anchor_date: due, last_occurrence_date: due, next_expected_date: due, status: "active", manual: true
      }.merge(attributes))
    end
end
