require "test_helper"

class BitcoinPurchaseTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @source = accounts(:depository)
    @account = accounts(:crypto)
    @account.accountable.update!(subtype: "exchange")
    @bitcoin = Security.create!(ticker: "BTCUSD", exchange_operating_mic: "BNCX", name: "Bitcoin", offline: true)
    BitcoinPurchase.stubs(:security).returns(@bitcoin)
  end

  test "a transfer and the BTC bought with it are booked together" do
    transfer = transfer_with_purchase("0.00523456")

    purchase = BitcoinPurchase.entries_of(transfer).sole
    assert_equal @account, purchase.account
    assert_equal 1500, purchase.amount
    assert_equal BigDecimal("0.00523456"), purchase.trade.qty
    assert_equal "Buy", purchase.trade.investment_activity_label
    assert_in_delta 1500, purchase.trade.qty * purchase.trade.price, 0.0001
  end

  test "the fee taken on arrival is not part of the purchase" do
    transfer = transfer_with_purchase("0.005", destination_fee_amount: 20)

    assert_equal 1480, BitcoinPurchase.entries_of(transfer).sole.amount
  end

  test "a repeated submission makes neither a second transfer nor a second purchase" do
    key = SecureRandom.uuid
    first = transfer_with_purchase("0.005", idempotency_key: key)

    assert_no_difference [ "Transfer.count", "Trade.count" ] do
      assert_equal first, transfer_with_purchase("0.005", idempotency_key: key)
    end
  end

  test "without an amount of BTC the transfer stays alone" do
    assert_no_difference "Trade.count" do
      assert transfer_with_purchase("").persisted?
    end
  end

  test "an account that cannot hold BTC gets no purchase" do
    @account.accountable.update!(subtype: "wallet")

    assert_no_difference "Trade.count" do
      transfer_with_purchase("0.005")
    end
  end

  test "the purchase follows the transfer's corrected amount" do
    transfer = transfer_with_purchase("0.005")
    transfer.inflow_transaction.entry.update!(amount: -1000)

    BitcoinPurchase.follow!(transfer)

    purchase = BitcoinPurchase.entries_of(transfer).sole
    assert_equal 1000, purchase.amount
    assert_equal 200_000, purchase.trade.price
  end

  test "deleting the transfer deletes the purchase" do
    transfer = transfer_with_purchase("0.005")

    assert_difference "Entry.count", -3 do
      transfer.destroy_with_entries!
    end
    assert_empty BitcoinPurchase.entries_of(transfer)
  end

  test "the opening price is taken in total or for one BTC, in any currency" do
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: 5.days.ago.to_date, rate: 1.2)
    opening = ->(attributes) { BitcoinPurchase::Opening.new({ qty: "0.01", date: 5.days.ago.to_date, currency: "USD", account_currency: "USD" }.merge(attributes)) }

    assert_equal 700, opening.(price: 700).value
    assert_equal 700, opening.(price: 70_000, price_kind: "per_unit").value
    assert_equal 840, opening.(price: 700, currency: "EUR").value
  end

  test "an opening without a price counts at the day's rate and at no known cost" do
    ExchangeRate.create!(from_currency: "BTC", to_currency: "USD", date: 5.days.ago.to_date, rate: 60_000)
    opening = BitcoinPurchase::Opening.new(qty: "0.01", date: 5.days.ago.to_date, account_currency: "USD")

    assert_equal 600, opening.value
    entry = opening.book!(@account)
    assert entry.trade.internal_movement?
    assert_equal 600, entry.amount
  end

  test "an account opened without a price holds the BTC with no cost and no debt" do
    date = 5.days.ago.to_date
    ExchangeRate.create!(from_currency: "BTC", to_currency: "USD", date: date, rate: 60_000)
    6.times { |i| Security::Price.create!(security: @bitcoin, date: i.days.ago.to_date, price: 60_000, currency: "USD") }
    opening = BitcoinPurchase::Opening.new(qty: "0.01", date: date, account_currency: "USD")
    account = Account.create_and_sync(
      { family: @family, owner: users(:family_admin), name: "Exchange", balance: opening.value, currency: "USD",
        accountable_type: "Crypto", accountable_attributes: { subtype: "exchange" } },
      skip_initial_sync: true, opening_balance_date: opening.money_date
    )
    opening.book!(account)

    Balance::Materializer.new(account.reload, strategy: :forward).materialize_balances

    holding = account.reload.current_holdings.sole
    assert_equal BigDecimal("0.01"), holding.qty
    assert_nil holding.avg_cost
    assert_equal 0, account.cash_balance
    assert_equal 600, account.balance
  end

  private
    def transfer_with_purchase(qty, **options)
      BitcoinPurchase.with_transfer(qty) do
        Transfer::Creator.new(family: @family, source_account_id: @source.id, destination_account_id: @account.id,
                              date: Date.current, amount: 1500, **options).create
      end
    end
end
