require "test_helper"

class Vehicle::PurchaseTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @day = 3.months.ago.to_date
    @bank = @family.accounts.create!(name: "Bank", currency: "USD", balance: 0, accountable: Depository.new)
    @bank.set_opening_anchor_balance(balance: 50_000, date: 1.year.ago.to_date)
    @car = @family.accounts.create!(name: "Car", currency: "USD", balance: 30_000, accountable: Vehicle.new)
    @car.set_opening_anchor_balance(balance: 30_000, date: @day)
  end

  test "bought from an account, a vehicle does not change what the family has" do
    book @bank

    assert_equal [ 50_000, 0 ], worth(@day - 1.day)
    assert_equal [ 20_000, 30_000 ], worth(@day)
    assert_equal [ 20_000, 30_000 ], worth(Date.current)
    assert_equal Money.new(30_000, "USD"), car.purchase_price
    assert_equal @day, car.purchased_on
    assert_equal @bank, car.purchase.paid_from
  end

  test "an expense already recorded becomes the payment, with its amount and day" do
    expense = create_transaction(account: @bank, amount: 29_500, date: @day - 5.days, name: "Dealer", excluded: true)

    assert_difference -> { @bank.entries.count } => 0, -> { Transfer.count } => 1 do
      book expense
    end

    assert_equal [ 20_500, 29_500 ], worth(@day - 5.days)
    assert_equal [ 20_500, 29_500 ], worth(Date.current)
    assert_equal "funds_movement", expense.transaction.reload.kind
    assert_not expense.reload.excluded
  end

  test "a transfer already made into the vehicle becomes its purchase instead of doubling it" do
    transfer = transfer_into_car(30_000, on: @day + 1.day)
    sync
    assert_equal 60_000, @car.reload.balance

    assert_no_difference("Transfer.count") { book transfer.outflow_transaction.entry }

    assert_equal [ 20_000, 30_000 ], worth(Date.current)
  end

  test "what the vehicle is worth by now stays" do
    @car.update!(balance: 24_000)

    book @bank

    assert_equal [ 20_000, 30_000 ], worth(@day)
    assert_equal [ 20_000, 24_000 ], worth(Date.current)
  end

  test "a payment in another currency makes the vehicle cost its price" do
    ExchangeRate.create!(from_currency: "USD", to_currency: "EUR", date: @day, rate: 0.9)
    euros = @family.accounts.create!(name: "Euros", currency: "EUR", balance: 0, accountable: Depository.new)

    book euros

    assert_equal 27_000, car.purchase.transfer.outflow_transaction.entry.amount
    assert_equal 30_000, car.purchase.price
  end

  test "nothing is booked without a rate or a price" do
    pounds = @family.accounts.create!(name: "Pounds", currency: "GBP", balance: 0, accountable: Depository.new)
    ExchangeRate.stubs(:find_or_fetch_rate).returns(nil)
    assert_no_difference("Entry.count") { assert_raises(ActiveRecord::RecordInvalid) { book pounds } }

    @car.set_opening_anchor_balance(balance: 0)
    assert_no_difference("Entry.count") { assert_raises(ActiveRecord::RecordInvalid) { book @bank } }
  end

  test "the price, the day and the account of the purchase can be changed" do
    book @bank
    other = @family.accounts.create!(name: "Card", currency: "USD", balance: 0, accountable: Depository.new)

    car.update!(initial_balance: 28_000, purchase_date: @day - 10.days, purchase_source: other)

    assert_equal [ 50_000, 28_000 ], worth(@day - 10.days)
    assert_equal [ 50_000, 0 ], worth(@day - 11.days)
    assert_equal [ 50_000, 28_000 ], worth(Date.current)
    assert_equal other, car.purchase.paid_from
    assert_equal 28_000, other.entries.sole.amount
  end

  test "the price counts what was paid in parts" do
    book @bank
    transfer_into_car(5_000)

    assert_equal 35_000, car.purchase_price.amount

    car.update!(initial_balance: 34_000)
    assert_equal 34_000, car.purchase_price.amount
    assert_equal 29_000, car.purchase.price
  end

  test "changed in its own window, the purchase takes the empty start along" do
    book @bank

    Transfer::Editor.new(car.purchase.transfer, date: @day - 1.month).save!

    assert_equal [ 20_000, 30_000 ], worth(@day - 1.month)
    assert_equal [ 20_000, 30_000 ], worth(Date.current)
  end

  test "a transfer moved to another account leaves the vehicle at its price" do
    book @bank
    savings = @family.accounts.create!(name: "Savings", currency: "USD", balance: 0, accountable: Depository.new)

    Transfer::Editor.new(car.purchase.transfer, to_account: savings).save!

    assert_not car.purchase.recorded?
    assert_equal [ 20_000, 30_000 ], worth(Date.current)
  end

  test "deleting the transfer gives the money back and leaves the vehicle at its price" do
    book @bank
    car.purchase.transfer.destroy_with_entries!

    assert_not car.purchase.recorded?
    assert_empty @bank.transactions
    assert_equal [ 50_000, 30_000 ], worth(Date.current)
    assert_equal 30_000, car.purchase_price.amount
  end

  test "unlinking the transfer leaves an expense and no income in the vehicle" do
    book @bank
    Transfer.find(car.purchase.transfer.id).destroy!

    assert_equal "standard", @bank.transactions.sole.kind
    assert_empty @car.reload.transactions
    assert_equal [ 20_000, 30_000 ], worth(Date.current)
  end

  test "deleting either half alone leaves the vehicle at its price, with no income in it" do
    book @bank
    Entry.find(car.purchase.transfer.outflow_transaction.entry.id).destroy!

    assert_empty @car.reload.transactions
    assert_equal [ 50_000, 30_000 ], worth(Date.current)

    book @bank
    Entry.find(car.purchase.transfer.inflow_transaction.entry.id).destroy!

    assert_empty @car.reload.transactions
    assert_equal "standard", @bank.transactions.sole.kind
    assert_equal 30_000, worth(Date.current).last
  end

  test "an advance paid before the purchase counts, whenever it is recorded" do
    advance = transfer_into_car(2_000, on: @day - 10.days)
    book @bank
    assert_equal [ 18_000, 32_000 ], worth(Date.current)
    assert_equal [ 48_000, 2_000 ], worth(@day - 1.day)

    advance.destroy_with_entries!
    transfer_into_car(3_000, on: @day - 20.days)
    assert_equal [ 17_000, 33_000 ], worth(Date.current)
    assert_equal 33_000, car.purchase_price.amount
  end

  test "the vehicle outlives the account that paid, and the account the vehicle" do
    book @bank
    Account.find(@bank.id).destroy!
    assert_equal 30_000, car.purchase_price.amount
    assert_empty car.account.transactions

    bank = @family.accounts.create!(name: "Bank 2", currency: "USD", balance: 0, accountable: Depository.new)
    book bank
    assert_difference("Vehicle.count", -1) { Account.find(@car.id).destroy! }
    assert bank.reload.persisted?
  end

  test "a sale takes the value away and never below nothing" do
    book @bank
    sell 31_000

    assert_equal [ 51_000, 0 ], worth(Date.current)
  end

  test "an ordinary operation in the vehicle's account leaves its value alone" do
    create_transaction(account: @car, amount: 500, date: @day + 1.day)

    assert_equal 30_000, worth(Date.current).last
  end

  private
    def car
      @car.reload.vehicle.reload
    end

    def book(source)
      car.purchase.book!(source)
    end

    def transfer_into_car(amount, on: @day)
      Transfer::Creator.new(family: @family, source_account_id: @bank.id, destination_account_id: @car.id, date: on, amount: amount).create
    end

    def sell(amount)
      Transfer::Creator.new(family: @family, source_account_id: @car.id, destination_account_id: @bank.id, date: Date.current, amount: amount).create
    end

    def sync
      [ @bank, @car ].each { |account| Balance::Materializer.new(Account.find(account.id), strategy: :forward).materialize_balances }
    end

    # What the bank and the car hold at the end of a day.
    def worth(date)
      sync
      [ @bank, @car ].map { |account| Balance.where(account_id: account.id).where(date: ..date).order(:date).last&.end_balance || 0 }
    end
end
