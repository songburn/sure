require "test_helper"

class BitcoinConversionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    bitcoin = Security.create!(ticker: "BTCUSD", exchange_operating_mic: "BNCX", name: "Bitcoin", offline: true)
    BitcoinPurchase.stubs(:security).returns(bitcoin)
    ExchangeRate.create!(from_currency: "BTC", to_currency: "USD", date: 50.days.ago.to_date, rate: 60_000)
    @account = Account.create_and_sync(
      { family: @user.family, owner: @user, name: "BTC", balance: BigDecimal("0.0052"), currency: "BTC",
        accountable_type: "Crypto", accountable_attributes: { subtype: "wallet" } },
      skip_initial_sync: true, opening_balance_date: 50.days.ago.to_date
    )
    Transfer::Creator.new(family: @user.family, source_account_id: accounts(:depository).id, destination_account_id: @account.id,
                          date: 10.days.ago.to_date, amount: 1000, exchange_rate: BigDecimal("0.0000202")).create
  end

  test "an account kept in BTC offers the conversion, others do not" do
    get account_url(@account)
    assert_select "a[href=?]", new_account_bitcoin_conversion_path(@account)

    get account_url(accounts(:crypto))
    assert_select "a[href$='bitcoin_conversion/new']", count: 0
  end

  test "asks for the opening price and for exact amounts" do
    get new_account_bitcoin_conversion_url(@account)

    assert_response :success
    assert_select "input[name=?][value=?]", "conversion[opening][qty]", "0.0052"
    assert_select "input[name^='conversion[quantities]'][value=?]", "0.0202"
  end

  test "converts" do
    inflow = @account.entries.find_by!(entryable_type: "Transaction")

    post account_bitcoin_conversion_url(@account), params: { conversion: {
      opening: { qty: "0.0052", date: 50.days.ago.to_date, price: "300", price_kind: "total", currency: "USD" },
      quantities: { inflow.id => "0.02023456" }
    } }

    assert_redirected_to account_path(@account, tab: "holdings")
    assert_equal [ BigDecimal("0.0052"), BigDecimal("0.02023456") ], @account.trades.order(:qty).pluck(:qty)
  end

  test "a wrong date comes back with the form" do
    post account_bitcoin_conversion_url(@account), params: { conversion: { opening: { qty: "0.0052", date: Date.current } } }

    assert_response :unprocessable_entity
    assert_equal "BTC", @account.reload.currency
  end

  test "an ordinary account is refused" do
    get new_account_bitcoin_conversion_url(accounts(:crypto))
    assert_redirected_to account_path(accounts(:crypto))
  end
end
