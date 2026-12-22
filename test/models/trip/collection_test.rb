require "test_helper"

class Trip::CollectionTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = @family.accounts.create!(name: "Trips", balance: 0, currency: "USD", accountable: Depository.new, owner: @user)
    @trip = @family.trips.create!(name: "Italy", starts_on: "2020-05-10", ends_on: "2020-05-12")
    @dinner = create_transaction(account: @account, amount: 30, date: "2020-05-10")
    @museum = create_transaction(account: @account, amount: 20, date: "2020-05-12")
    @ticket = create_transaction(account: @account, amount: 200, date: "2020-04-01")
    create_transaction(account: @account, amount: -500, date: "2020-05-11")
    create_transaction(account: @account, amount: 500, date: "2020-05-11", kind: "funds_movement")
  end

  test "offers the spending of the trip's dates, all ticked at first" do
    assert_equal [ @museum, @dinner ], collection.entries
    assert collection.entries.all? { |entry| collection.ticked?(entry) }
  end

  test "regular bills start unticked" do
    bill = create_transaction(account: @account, amount: 900, date: "2020-05-11", name: "Rent")
    series = @family.recurring_transactions.create!(account: @account, name: "Rent", amount: 900, currency: "USD", expected_day_of_month: 11,
                                                    last_occurrence_date: "2020-05-11", next_expected_date: "2020-06-11", status: "active")
    occurrence = series.recurring_occurrences.create!(family: @family, due_on: "2020-05-11", original_due_on: "2020-05-11", expected_amount: 900, currency: "USD")
    RecurringTransaction::Allocator.new(occurrence).allocate!(entry: bill, source: "user_confirmed")

    assert_not collection.ticked?(bill)
    assert collection.ticked?(@dinner)
  end

  test "saving adds and removes, and leaves what was paid outside the dates" do
    @trip.add(@ticket.transaction)
    @trip.add(@dinner.transaction)

    assert collection.ticked?(@dinner)
    assert_not collection.ticked?(@museum)

    collection.update!([ @museum.id ])

    assert_equal [ @museum, @ticket ].map(&:entryable_id).sort, @trip.tag.transactions.pluck(:id).sort
  end

  private
    def collection
      Trip::Collection.new(@trip, user: @user)
    end
end
