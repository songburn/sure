require "test_helper"

class Vehicle::DepreciationTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @day = 14.months.ago.to_date.change(day: 10)
  end

  test "a year takes off the whole rate, a little every month" do
    car = vehicle(rate: 15, price: 100_000, on: @day)

    assert_equal 100_000, value(car, @day + 1.month - 1.day)
    assert_in_delta 98_655, value(car, @day + 1.month), 1
    assert_equal value(car, @day + 1.month), value(car, @day + 2.months - 1.day)
    assert_in_delta 85_000, value(car, @day + 12.months), 0.1
  end

  test "the current value is worked out up to today" do
    car = vehicle(rate: 15, price: 100_000, on: @day)

    assert_equal Date.current, car.balances.maximum(:date)
    assert_equal value(car, Date.current), car.reload.balance
    assert_operator car.balance, :<, 85_000
  end

  test "without a rate the value stays" do
    car = vehicle(rate: nil, price: 100_000, on: @day)

    assert_equal 100_000, car.reload.balance
  end

  test "a value set by hand starts the count again" do
    car = vehicle(rate: 15, price: 100_000, on: @day)
    valued = @day + 40.days
    create_valuation(account: car, date: valued, amount: 90_000)
    sync(car)

    assert_equal 90_000, value(car, valued)
    assert_equal 90_000, value(car, valued + 1.month - 1.day)
    assert_in_delta 76_500, value(car, valued + 12.months), 0.1
  end

  test "a purchase on the last day of a month is counted on the last day of shorter ones" do
    travel_to Date.new(2026, 6, 15) do
      car = vehicle(rate: 12, price: 10_000, on: Date.new(2026, 1, 31))

      assert_equal 10_000, value(car, Date.new(2026, 2, 27))
      assert_operator value(car, Date.new(2026, 2, 28)), :<, 10_000
      assert_equal value(car, Date.new(2026, 2, 28)), value(car, Date.new(2026, 3, 30))
      assert_operator value(car, Date.new(2026, 3, 31)), :<, value(car, Date.new(2026, 3, 30))
    end
  end

  test "it is an adjustment of the balance, not money that came or went" do
    car = vehicle(rate: 15, price: 100_000, on: @day)
    day = car.balances.find_by!(date: @day + 1.month)

    assert_equal [ 0, 0 ], [ day.non_cash_inflows, day.non_cash_outflows ]
    assert_equal day.end_non_cash_balance - day.start_non_cash_balance, day.non_cash_adjustments
  end

  test "taking the rate away keeps what the vehicle is worth today" do
    car = vehicle(rate: 15, price: 100_000, on: @day)
    worth = car.reload.balance

    car.vehicle.update!(depreciation_rate: nil)
    sync(car)

    assert_equal worth, car.reload.balance
  end

  test "the rate is a percentage" do
    car = vehicle(rate: nil, price: 100, on: @day).vehicle

    [ 0, -5, 100 ].each { |rate| assert_not car.tap { |c| c.depreciation_rate = rate }.valid?, rate }
    assert car.tap { |c| c.depreciation_rate = 15.5 }.valid?
  end

  private
    def vehicle(rate:, price:, on:)
      car = @family.accounts.create!(name: "Car", currency: "USD", balance: price, accountable: Vehicle.new(depreciation_rate: rate))
      car.set_opening_anchor_balance(balance: price, date: on)
      sync(car)
      car
    end

    def sync(car)
      Balance::Materializer.new(car, strategy: :forward).materialize_balances
    end

    def value(car, date)
      car.balances.find_by!(date: date).end_balance
    end
end
