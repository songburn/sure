require "test_helper"

class Bills::OperationSearchTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 31, 12)
    @user = users(:family_admin)
    @family = @user.family
    @family.recurring_transactions.destroy_all
    Entry.where(account: @family.accounts).destroy_all
    @account = accounts(:depository)
    due = Date.new(2026, 12, 27)
    @bill = @family.recurring_transactions.create!(
      name: "Garage rent", account: @account, amount: 250, currency: "USD", expected_day_of_month: 27,
      anchor_date: due, last_occurrence_date: due, next_expected_date: due, status: "active", manual: true
    )
    @occurrence = @bill.recurring_occurrences.order(:due_on).first
  end

  test "the closest in amount comes first, then in date" do
    later = entry("Later", 240, 30)
    nearer = entry("Nearer", 240, 28)
    exact = entry("Exact", 250, 10)

    assert_equal [ exact, nearer, later ], search.entries
  end

  test "words look further than the days around the due date" do
    old = entry("Garage 100%", 250, 1, month: 6)
    entry("Shop", 250, 28)

    assert_not_includes search.entries, old
    assert_equal [ old ], search("garage").entries
    assert_equal [ old ], search("100%").entries
    assert_empty search("_").entries, "what is typed is no pattern"
  end

  test "income, transfers, excluded operations and what is still to come are left out" do
    entry("Refund", -250, 28)
    entry("To savings", 250, 28, kind: "funds_movement")
    entry("Excluded", 250, 28).update!(excluded: true)
    @account.entries.create!(date: Date.new(2027, 1, 2), amount: 250, currency: "USD", name: "Next year", entryable: Transaction.new)

    assert_empty search.entries
  end

  test "an operation that pays something already is neither shown nor found" do
    paying = entry("Garage", 250, 28)
    RecurringTransaction::Allocator.new(@occurrence).allocate!(entry: paying)

    assert_empty search.entries
    assert_nil search.find(paying.id)
  end

  test "only accounts the person may see are searched" do
    hidden = accounts(:investment)
    hidden.update!(owner: users(:family_member))
    AccountShare.where(account: hidden, user: @user).destroy_all
    secret = hidden.entries.create!(date: Date.new(2026, 12, 28), amount: 250, currency: "USD", name: "Secret", entryable: Transaction.new)

    assert_empty search.entries
    assert_nil search.find(secret.id)
  end

  private
    def search(query = nil)
      Bills::OperationSearch.new(@occurrence, user: @user, query: query)
    end

    def entry(name, amount, day, month: 12, kind: "standard")
      @account.entries.create!(date: Date.new(2026, month, day), amount: amount, currency: "USD", name: name, entryable: Transaction.new(kind: kind))
    end
end
