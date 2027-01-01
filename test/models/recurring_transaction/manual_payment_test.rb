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

  test "an operation a person picked closes the payment, whatever was said about it before" do
    occurrence = late(bill)
    picked = entry(120)
    RecurringTransaction::Allocator.new(occurrence).reject_suggestion!(suggest(occurrence, picked))
    other = @family.recurring_transactions.create!(
      name: "Other bill", account: @account, amount: 120, currency: "USD", expected_day_of_month: 28,
      last_occurrence_date: Date.new(2026, 12, 28), next_expected_date: Date.new(2026, 12, 28), status: "active", manual: true
    )
    suggest(late(other), picked)

    payment(occurrence).link!(picked, categorize: false)
    payment(occurrence).link!(picked, categorize: false) # an answer sent twice

    assert_predicate occurrence.reload, :paid?
    assert_equal picked, occurrence.allocations.sole.entry
    assert_empty RecurringMatchRejection.where(entry: picked)
    assert_empty late(other).allocations, "the guess elsewhere is settled"
  end

  test "undoing a pick leaves the operation, no question and no learned name" do
    occurrence = late(bill)
    picked = entry(250)
    payment(occurrence).link!(picked, categorize: false)
    assert_includes occurrence.recurring_transaction.reload.matcher_hints["name_aliases"], "GARAGE LTD"

    assert_no_difference(-> { Entry.count }) { payment(occurrence).undo! }

    assert_predicate occurrence.reload, :scheduled?
    assert_empty occurrence.allocations
    assert_empty Array(occurrence.recurring_transaction.reload.matcher_hints["name_aliases"])
  end

  test "an operation without a name teaches the payment none" do
    series = bill
    nameless = I18n.t("quick_entries.unnamed", locale: :ru)
    payment(late(series)).link!(entry(250, name: nameless), categorize: false)
    assert_empty Array(series.reload.matcher_hints["name_aliases"])

    # One learned before that was so claims no other payment either.
    series.update!(matcher_hints: series.matcher_hints.merge("name_aliases" => [ nameless, "GARAGE LTD" ]))
    assert_equal Set["garage rent", "garage ltd"], series.known_names
    travel_to Time.zone.local(2027, 1, 27, 12)
    RecurringTransaction::OccurrenceGenerator.new(series).generate!
    other = entry(255, name: nameless, date: Date.current)
    RecurringTransaction::Matcher.new(@family).run!
    assert_empty other.recurring_allocations
  end

  test "a detached operation stays, and the matcher does not link it again" do
    series = bill(name: "GARAGE LTD")
    occurrence = late(series)
    wrong = entry(250)
    RecurringTransaction::Matcher.new(@family).run!
    linked = occurrence.reload.allocations.sole
    assert_equal wrong, linked.entry
    payment(occurrence).accept!(linked, categorize: false) if linked.allocation_suggested?
    assert_predicate occurrence.reload, :paid?

    assert_no_difference(-> { Entry.count }) { payment(occurrence).detach!(linked.reload) }
    assert_predicate occurrence.reload, :scheduled?
    assert_nil occurrence.expected_amount
    assert_empty occurrence.allocations

    RecurringTransaction::Matcher.new(@family).run!
    assert_empty occurrence.reload.allocations
  end

  test "an operation written for the payment is not detached" do
    by_button = late(bill)
    payment(by_button).pay!
    by_itself = late(bill(name: "Rent"))
    RecurringTransaction::Allocator.new(by_itself).allocate!(entry: entry(250), source: "auto_matched")

    [ by_button, by_itself ].each do |occurrence|
      payment(occurrence).detach!(occurrence.reload.allocations.sole)
      assert_predicate occurrence.reload, :paid?
    end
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

    def entry(amount, name: "GARAGE LTD", date: Date.new(2026, 12, 28))
      @account.entries.create!(date: date, amount: amount, currency: "USD", name: name, entryable: Transaction.new)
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
