require "application_system_test_case"

class BitcoinPurchasesTest < ApplicationSystemTestCase
  setup do
    BitcoinPurchase.stubs(:security).returns(Security.create!(ticker: "BTCUSD", exchange_operating_mic: "BNCX", name: "Bitcoin", offline: true))
    sign_in @user = users(:family_admin)
    @account = accounts(:crypto)
    @account.accountable.update!(subtype: "exchange")
  end

  test "a transfer asks for the BTC bought only when it goes to an account that holds BTC" do
    visit transactions_url
    click_on "New transaction"
    click_on "Transfer"
    assert_text "New transfer"

    select_ds("From", accounts(:depository))
    select_ds("To", accounts(:credit_card))
    assert_no_field "BTC bought"

    select_ds("To", @account)
    fill_in "transfer[amount]", with: 500
    fill_in "BTC bought", with: "0.00523456"
    click_button "Create transfer"

    within("#entry-group-#{Date.current}") { assert_text "Transfer to #{@account.name}" }
    purchase = @account.trades.joins(:entry).order("entries.created_at").last
    assert_equal [ BigDecimal("0.00523456"), 500 ], [ purchase.qty, purchase.entry.amount ]
  end
end
