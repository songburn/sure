require "test_helper"

class CryptosControllerTest < ActionDispatch::IntegrationTest
  include AccountableResourceInterfaceTest

  setup do
    sign_in @user = users(:family_admin)
    @account = accounts(:crypto)
    @family = @user.family
  end

  test "create persists subtype so account supports trades" do
    Family.any_instance.stubs(:get_link_token).returns("test-link-token")

    assert_difference "@family.accounts.count", 1 do
      post cryptos_path, params: {
        account: {
          name: "Crypto Exchange Account",
          balance: 0,
          currency: @family.currency,
          accountable_type: "Crypto",
          accountable_attributes: { subtype: "exchange", tax_treatment: "taxable" }
        }
      }
    end

    assert_response :redirect
    created = Account.find(URI(response.location).path.split("/").last)
    assert_redirected_to created
    assert_equal "exchange", created.accountable.subtype, "subtype must be persisted for trades API"
    assert created.supports_trades?, "exchange crypto account must support trades"
  end

  test "update persists subtype" do
    @account.accountable.update_column(:subtype, nil)
    assert_nil @account.reload.accountable.subtype
    refute @account.supports_trades?

    patch crypto_path(@account), params: {
      account: {
        name: @account.name,
        balance: @account.balance,
        currency: @account.currency,
        accountable_attributes: { id: @account.accountable_id, subtype: "exchange", tax_treatment: "taxable" }
      }
    }

    assert_redirected_to @account
    @account.reload
    assert_equal "exchange", @account.accountable.subtype
    assert @account.supports_trades?
  end

  test "a method sent with a switch from exchange to wallet is dropped and starts no sync" do
    @account.accountable.update!(subtype: "exchange")
    Account.any_instance.expects(:sync_later).never

    patch crypto_path(@account), params: { account: { subtype: "wallet", cost_basis_method: "fifo" } }

    @account.reload
    assert_equal "wallet", @account.accountable.subtype
    assert @account.cost_basis_average?
  end

  test "a method sent with a switch from wallet to exchange is kept and starts one sync" do
    @account.accountable.update!(subtype: "wallet")
    Account.any_instance.expects(:sync_later).once

    patch crypto_path(@account), params: { account: { subtype: "exchange", cost_basis_method: "fifo" } }

    @account.reload
    assert_equal "exchange", @account.accountable.subtype
    assert @account.cost_basis_fifo?
  end

  test "a new account opens with BTC as a position bought for the price given" do
    stub_bitcoin

    post cryptos_path, params: { account: {
      name: "BTC", balance: 0, currency: @family.currency, accountable_type: "Crypto", accountable_attributes: { subtype: "exchange" },
      opening_bitcoin: { qty: "0.00523456", date: 20.days.ago.to_date, price: "300", price_kind: "total", currency: "USD" }
    } }

    created = @family.accounts.order(:created_at).last
    assert_redirected_to created
    purchase = created.entries.find_by!(entryable_type: "Trade")
    assert_equal [ BigDecimal("0.00523456"), 300, 20.days.ago.to_date ], [ purchase.trade.qty, purchase.amount, purchase.date ]
    assert_equal [ 300, 21.days.ago.to_date ], [ created.opening_anchor_balance, created.opening_anchor_date ]
  end

  test "a wrong opening comes back with the form and creates nothing" do
    stub_bitcoin

    assert_no_difference "Account.count" do
      post cryptos_path, params: { account: {
        name: "BTC", balance: 0, currency: @family.currency, accountable_type: "Crypto",
        opening_bitcoin: { qty: "0.005", date: 2.days.from_now.to_date }
      } }
    end
    assert_response :unprocessable_entity
    assert_select "input[name=?][value=?]", "account[opening_bitcoin][qty]", "0.005"
  end

  test "a new account cannot be kept in BTC" do
    post cryptos_path, params: { account: { name: "BTC", balance: 1, currency: "BTC", accountable_type: "Crypto" } }

    assert_equal @family.currency, @family.accounts.order(:created_at).last.currency
  end

  test "a new account asks for BTC rather than for a balance in some currency" do
    get new_crypto_url

    assert_select "input[name=?]", "account[opening_bitcoin][qty]"
    assert_select "input[type=hidden][name=?][value=?]", "account[currency]", @family.currency
    assert_select "select[name=?]", "account[currency]", count: 0
  end

  private
    def stub_bitcoin
      BitcoinPurchase.stubs(:security).returns(Security.create!(ticker: "BTCUSD", exchange_operating_mic: "BNCX", name: "Bitcoin", offline: true))
    end
end
