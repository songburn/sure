require "test_helper"

class Trip::SummaryTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = @family.accounts.create!(name: "Trips", balance: 0, currency: "USD", accountable: Depository.new, owner: @user)
    @trip = @family.trips.create!(name: "Italy", starts_on: "2020-05-10", ends_on: "2020-05-13")
    @food = @family.categories.create!(name: "Trip food")
    @cafe = @family.categories.create!(name: "Trip cafe", parent: @food)
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: "2020-05-01", rate: 1.5)

    pay 40, "2020-05-10", category: @food
    pay 100, "2020-05-11", category: @cafe, currency: "EUR"
    pay(-10, "2020-05-12", category: @cafe)
    pay 200, "2020-04-01"
    create_transaction(account: @account, amount: 999, date: "2020-05-11")
  end

  test "adds up what was spent, less what came back" do
    assert_equal Money.new(380, "USD"), summary.total
  end

  test "splits off what was paid outside the dates and averages the rest" do
    assert_equal Money.new(180, "USD"), summary.total_on_the_way
    assert_equal Money.new(200, "USD"), summary.total_outside_dates
    assert_equal Money.new(45, "USD"), summary.per_day
  end

  test "groups subcategories under their main category" do
    uncategorized, food = summary.categories

    assert uncategorized.category.uncategorized?
    assert_equal [ @food, Money.new(180, "USD"), 3 ], [ food.category, food.total, food.count ]
    assert_equal [ [ @cafe, Money.new(140, "USD") ] ], food.subcategories.map { |row| [ row.category, row.total ] }
  end

  test "shows other currencies as they were paid" do
    assert_equal [ Money.new(100, "EUR") ], summary.foreign_totals
    assert_not summary.missing_rates?
  end

  test "says when a currency has no rate" do
    pay 100, "2020-05-11", currency: "ISK"

    assert summary.missing_rates?
  end

  test "counts what was left out of the statistics" do
    pay(500, "2020-05-12", category: @food).entry.update!(excluded: true)

    assert_equal Money.new(880, "USD"), summary.total
    assert_equal Money.new(680, "USD"), summary.total_on_the_way
    assert_equal Money.new(680, "USD"), summary.categories.find { |row| row.category == @food }.total
  end

  test "shows a foreign payment left out of the statistics as it was paid" do
    pay(50, "2020-05-12", currency: "EUR").entry.update!(excluded: true)

    assert_equal [ Money.new(150, "EUR") ], summary.foreign_totals
  end

  private
    def summary
      @summary ||= Trip::Summary.new(@trip, user: @user)
    end

    def pay(amount, date, **attributes)
      create_transaction(account: @account, amount: amount, date: date, **attributes).transaction.tap { |transaction| @trip.add(transaction) }
    end
end
