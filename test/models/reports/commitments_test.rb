require "test_helper"

class Reports::CommitmentsTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => true))
    @family = @user.family
    @family.recurring_transactions.destroy_all
    @account = @family.accounts.create!(name: "Everyday", balance: 0, currency: "USD", accountable: Depository.new, owner: @user)
    @period = Period.custom(start_date: Date.new(2020, 5, 1), end_date: Date.new(2020, 5, 31))
  end

  test "adds up a month and a year of the active subscriptions" do
    subscribe "Music", 10
    subscribe "Films", 15
    subscribe "Paused", 100, status: "inactive"
    subscribe "Rent", 900, bill_type: "bill"

    assert_equal Money.new(25, "USD"), commitments.subscriptions_monthly
    assert_equal Money.new(300, "USD"), commitments.subscriptions_yearly
  end

  test "a subscription with no exchange rate is left out" do
    subscribe "Music", 10
    subscribe "Abroad", 15, currency: "PLN"

    assert_equal Money.new(10, "USD"), commitments.subscriptions_monthly
  end

  test "counts the trips' part of the period's spending" do
    trip = @family.trips.create!(name: "Italy", starts_on: "2020-05-10", ends_on: "2020-05-13")
    create_transaction(account: @account, amount: 100, date: "2020-05-11", tags: [ trip.tag ])
    create_transaction(account: @account, amount: 50, date: "2020-04-11", tags: [ trip.tag ])
    create_transaction(account: @account, amount: 300, date: "2020-05-20")

    assert_equal Money.new(100, "USD"), commitments.trips_total
    assert_in_delta 25, commitments.trips_share, 0.01
  end

  test "money back lowers the spending the trips are compared with" do
    clothes = @family.categories.create!(name: "Coats")
    trip = @family.trips.create!(name: "Italy", starts_on: "2020-05-10", ends_on: "2020-05-13")
    create_transaction(account: @account, amount: 100, date: "2020-05-11", tags: [ trip.tag ])
    create_transaction(account: @account, amount: 500, date: "2020-05-20", category: clothes)
    create_transaction(account: @account, amount: -200, date: "2020-05-21", category: clothes)

    assert_in_delta 25, commitments.trips_share, 0.01
  end

  test "without trips their total is zero, not everything" do
    create_transaction(account: @account, amount: 300, date: "2020-05-20")

    assert_predicate commitments.trips_total, :zero?
  end

  test "a trip costs what it costs, in the statistics or not" do
    trip = @family.trips.create!(name: "Italy", starts_on: "2020-05-10", ends_on: "2020-05-13")
    create_transaction(account: @account, amount: 100, date: "2020-05-11", tags: [ trip.tag ])
    create_transaction(account: @account, amount: 500, date: "2020-05-12", tags: [ trip.tag ], excluded: true)
    create_transaction(account: @account, amount: 200, date: "2020-05-20")

    assert_equal Money.new(600, "USD"), commitments.trips_total
    assert_in_delta 75, commitments.trips_share, 0.01
  end

  private
    def commitments = Reports::Commitments.new(@user, period: @period)

    def subscribe(name, amount, bill_type: "subscription", status: "active", currency: "USD")
      @family.recurring_transactions.create!(
        account: @account, name: name, amount: amount, currency: currency, bill_type: bill_type, status: status, manual: true,
        expected_day_of_month: 5, last_occurrence_date: 20.days.ago.to_date, next_expected_date: 10.days.from_now.to_date
      )
    end
end
