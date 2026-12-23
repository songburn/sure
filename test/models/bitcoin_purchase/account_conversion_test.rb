require "test_helper"

class BitcoinPurchase::AccountConversionTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @source = accounts(:depository)
    @bitcoin = Security.create!(ticker: "BTCUSD", exchange_operating_mic: "BNCX", name: "Bitcoin", offline: true)
    BitcoinPurchase.stubs(:security).returns(@bitcoin)
    60.times { |i| ExchangeRate.create!(from_currency: "BTC", to_currency: "USD", date: i.days.ago.to_date, rate: 60_000) }
    60.times { |i| Security::Price.create!(security: @bitcoin, date: i.days.ago.to_date, price: 60_000, currency: "USD") }

    @account = Account.create_and_sync(
      { family: @family, owner: users(:family_admin), name: "BTC", balance: BigDecimal("0.0052"), currency: "BTC",
        accountable_type: "Crypto", accountable_attributes: { subtype: "wallet" } },
      skip_initial_sync: true, opening_balance_date: 50.days.ago.to_date
    )
    @transfer = Transfer::Creator.new(family: @family, source_account_id: @source.id, destination_account_id: @account.id,
                                      date: 10.days.ago.to_date, amount: 1000, exchange_rate: BigDecimal("0.0000202")).create
  end

  test "the BTC become a position, bought for what was transferred" do
    conversion = conversion(price: 300, quantities: { inflow.id => "0.02023456" })

    assert conversion.convert!

    @account.reload
    assert_equal "USD", @account.currency
    assert @account.supports_trades?
    opening, bought = @account.entries.where(entryable_type: "Trade").order(:date).to_a
    assert_equal [ BigDecimal("0.0052"), 300 ], [ opening.trade.qty, opening.amount ]
    assert_equal [ BigDecimal("0.02023456"), 1000 ], [ bought.trade.qty, bought.amount ]
    assert_equal [ -1000, "USD" ], [ inflow.reload.amount, inflow.currency ]
    assert_equal [ bought ], BitcoinPurchase.entries_of(@transfer).to_a

    sync
    holding = @account.current_holdings.sole
    assert_equal BigDecimal("0.02543456"), holding.qty
    assert_in_delta 1300, holding.avg_cost.amount * holding.qty, 0.01
    assert_equal 0, @account.reload.cash_balance
    assert_in_delta 1526.07, @account.balance, 0.01
    assert_not BitcoinPurchase::AccountConversion.possible?(@account)
  end

  test "an opening without a price gets a position at no known cost" do
    assert conversion.convert!
    sync

    assert_nil @account.current_holdings.sole.avg_cost
    assert_equal 0, @account.reload.cash_balance
    assert_equal 0, @account.balances.find_by!(date: 50.days.ago.to_date).net_market_flows
  end

  test "BTC sent back, spent and corrected by hand end in the same amount" do
    Transfer::Creator.new(family: @family, source_account_id: @account.id, destination_account_id: @source.id,
                          date: 8.days.ago.to_date, amount: BigDecimal("0.01"), exchange_rate: 61_000).create
    @account.entries.create!(name: "Fee", date: 6.days.ago.to_date, amount: BigDecimal("0.001"), currency: "BTC", entryable: Transaction.new)
    @account.entries.create!(name: "Count", date: 4.days.ago.to_date, amount: BigDecimal("0.03"), currency: "BTC", entryable: Valuation.new(kind: "reconciliation"))

    assert conversion(price: 300).convert!
    sync

    assert_equal BigDecimal("0.03"), @account.current_holdings.sole.qty
    assert_equal 0, @account.reload.cash_balance
    assert_equal 0, @account.entries.where(currency: "BTC").count
    sold = @account.entries.where(entryable_type: "Trade").order(:date).third
    assert_equal [ BigDecimal("-0.01"), -610 ], [ sold.trade.qty, sold.amount ]
  end

  test "the opening cannot come after the first operation" do
    conversion = conversion(price: 300, date: 5.days.ago.to_date)

    assert_not conversion.convert!
    assert conversion.errors[:date].any?
    assert_equal "BTC", @account.reload.currency
  end

  test "nothing changes when a day has no rate" do
    @account.entries.create!(name: "Fee", date: 6.days.ago.to_date, amount: BigDecimal("0.001"), currency: "BTC", entryable: Transaction.new)
    ExchangeRate.stubs(:find_or_fetch_rate).returns(nil)

    assert_raises(BitcoinPurchase::AccountConversion::NoRate) { conversion(price: 300).convert! }
    assert_equal "BTC", @account.reload.currency
    assert_equal 0, @account.trades.count
  end

  private
    def conversion(quantities: {}, **opening)
      BitcoinPurchase::AccountConversion.new(@account, opening: opening, quantities: quantities)
    end

    def inflow = @transfer.inflow_transaction.entry

    def sync
      Balance::Materializer.new(@account.reload, strategy: :forward).materialize_balances
      @account.reload
    end
end
