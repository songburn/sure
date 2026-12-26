require "test_helper"

class Transfer::EditorTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:dylan_family)
    @checking = accounts(:depository)
    @card = accounts(:credit_card)
    @brokerage = accounts(:investment)
    @savings = @family.accounts.create!(name: "Savings", balance: 100, currency: "USD", accountable: Depository.new)
    @euros = @family.accounts.create!(name: "Euros", balance: 100, currency: "EUR", accountable: Depository.new)
    ExchangeRate.create!(from_currency: "USD", to_currency: "EUR", date: Date.current, rate: 0.9)
    ExchangeRate.create!(from_currency: "EUR", to_currency: "USD", date: Date.current, rate: 1.1)
  end

  test "the money goes to another account, with the names of both halves" do
    transfer = create(from: @checking, to: @savings)
    edit transfer, to_account: @card

    assert_equal [ @checking, @card ], accounts_of(transfer)
    assert_equal [ "Payment to #{@card.name}", "Payment from #{@checking.name}" ], legs(transfer).map(&:name)
    assert_equal "cc_payment", transfer.outflow_transaction.kind
    assert_equal [ 100, -100 ], legs(transfer).map(&:amount)
    assert legs(transfer).all?(&:user_modified?)
  end

  test "a name of the user's own stays" do
    transfer = create(from: @checking, to: @savings)
    transfer.outflow_transaction.entry.update!(name: "For the holidays")
    edit transfer, to_account: @card

    assert_equal [ "For the holidays", "Payment from #{@checking.name}" ], legs(transfer).map(&:name)
  end

  test "swapped, each fee follows its side" do
    transfer = create(from: @checking, to: @savings, source_fee_amount: 2, destination_fee_amount: 3)
    edit transfer, from_account: @savings, to_account: @checking

    assert_equal [ @savings, @checking ], accounts_of(transfer)
    assert_equal [ 2, 3 ], [ transfer.derived_source_fee_amount, transfer.derived_destination_fee_amount ]
    assert_equal [ "Transfer fee — Transfer from #{@savings.name}", "Transfer fee — Transfer to #{@checking.name}" ], transfer.fee_transactions.map { |fee| fee.entry.name }.sort
  end

  test "a fee is as many of the new currency, like the amount" do
    transfer = create(from: @checking, to: @euros, source_fee_amount: 2)
    edit transfer, from_account: @euros, to_account: @checking

    fee = transfer.fee_transactions.sole.entry
    assert_equal [ @euros, 2, "EUR" ], [ fee.account, fee.amount, fee.currency ]
  end

  test "an account in another currency takes the market's rate, or the given one" do
    transfer = create(from: @checking, to: @savings)
    edit transfer, to_account: @euros
    assert_equal [ [ 100, "USD" ], [ -90, "EUR" ] ], legs(transfer).map { |leg| [ leg.amount, leg.currency ] }

    edit transfer, from_account: @euros, to_account: @checking, exchange_rate: 1.2
    assert_equal [ [ 100, "EUR" ], [ -120, "USD" ] ], legs(transfer).map { |leg| [ leg.amount, leg.currency ] }
  end

  test "the rate it had stays with another amount or day" do
    transfer = create(from: @checking, to: @euros, exchange_rate: 0.8)
    edit transfer, amount: 50, date: Date.yesterday

    assert_equal [ 50, -40 ], legs(transfer).map(&:amount)
    assert_equal [ Date.yesterday ], legs(transfer).map(&:date).uniq
  end

  test "the day is that of both halves and the fees" do
    transfer = create(from: @checking, to: @savings, source_fee_amount: 2)
    edit transfer, date: 3.days.ago.to_date

    assert_equal [ 3.days.ago.to_date ], [ *legs(transfer), *transfer.fee_transactions.map(&:entry) ].map(&:date).uniq
  end

  test "halves with days of their own keep them until another day is chosen" do
    transfer = create(from: @checking, to: @savings)
    transfer.inflow_transaction.entry.update!(date: 2.days.ago)
    edit transfer, amount: 70, date: Date.current

    assert_equal [ Date.current, 2.days.ago.to_date ], legs(transfer).map(&:date)
  end

  test "nothing changed, nothing is written" do
    transfer = create(from: @checking, to: @euros, exchange_rate: 0.8)
    Account.any_instance.expects(:sync_later).never

    assert_no_changes -> { legs(transfer).map(&:updated_at) } do
      edit transfer, from_account: @checking, to_account: @euros, amount: 100, date: Date.current, exchange_rate: 0.8
    end
  end

  test "it counts as a contribution by where it goes now, not by the choice made for another account" do
    transfer = create(from: @checking, to: @brokerage)
    transfer.update_investment_contribution!(false)
    edit transfer, to_account: @savings
    assert_equal "funds_movement", transfer.outflow_transaction.kind

    edit transfer, to_account: @brokerage
    assert_equal "investment_contribution", transfer.outflow_transaction.kind
    assert_equal @family.investment_contributions_category, transfer.outflow_transaction.category

    edit transfer, to_account: @card
    assert_equal "cc_payment", transfer.outflow_transaction.kind
    assert_nil transfer.outflow_transaction.category
  end

  test "the account it left is counted anew too" do
    transfer = create(from: @checking, to: @savings)
    Sync.delete_all
    edit transfer, to_account: @card

    assert_equal [ @checking, @savings, @card ].map(&:id).sort, Sync.pluck(:syncable_id).sort
  end

  test "neither the same account on both sides nor a rate nobody knows" do
    transfer = create(from: @checking, to: @savings)
    assert_raises(ActiveRecord::RecordInvalid) { edit transfer, to_account: @checking }

    zloty = @family.accounts.create!(name: "Zloty", balance: 1, currency: "PLN", accountable: Depository.new)
    ExchangeRate.stubs(:find_or_fetch_rate).returns(nil)
    assert_raises(Money::ConversionError) { edit Transfer.find(transfer.id), to_account: zloty }
    assert_equal [ @checking, @savings ], accounts_of(transfer)
  end

  test "what came from a bank, belongs to a split or is only suggested stays" do
    linked = create(from: @checking, to: @savings)
    linked.inflow_transaction.entry.update!(external_id: "bank-1", source: "plaid")
    suggested = create(from: @checking, to: @savings)
    suggested.update!(status: "pending")

    [ linked, suggested ].each do |transfer|
      edit transfer, to_account: @card, amount: 5
      assert_equal [ @checking, @savings ], accounts_of(transfer)
      assert_equal 100, transfer.outflow_transaction.entry.amount
    end

    Entry.any_instance.stubs(:split_child?).returns(true)
    assert Transfer::Editor.locked?(create(from: @checking, to: @savings))
  end

  test "the bitcoin bought with the money goes along, or keeps it where it is" do
    crypto = accounts(:crypto)
    crypto.accountable.update!(subtype: "exchange")
    other = @family.accounts.create!(name: "Second exchange", balance: 0, currency: "USD", accountable: Crypto.new(subtype: "exchange"))
    bitcoin = Security.create!(ticker: "BTCUSD", exchange_operating_mic: "BNCX", name: "Bitcoin", offline: true)
    BitcoinPurchase.stubs(:security).returns(bitcoin)
    transfer = BitcoinPurchase.with_transfer("0.005") { build(from: @checking, to: crypto) }

    edit transfer, to_account: other, date: Date.yesterday
    purchase = BitcoinPurchase.entries_of(transfer).sole
    assert_equal [ other, Date.yesterday ], [ purchase.account, purchase.date ]

    error = assert_raises(ActiveRecord::RecordInvalid) { edit transfer, to_account: @savings }
    assert_equal [ I18n.t("transfers.update.bitcoin_purchase") ], error.record.errors.full_messages
  end

  private
    def build(from:, to:, **options)
      Transfer::Creator.new(family: @family, source_account_id: from.id, destination_account_id: to.id, date: Date.current, amount: 100, **options).create
    end
    alias_method :create, :build

    def edit(transfer, **changes)
      Transfer.transaction do
        Transfer.lock.find(transfer.id)
        Transfer::Editor.new(transfer, **changes).save!
      end
      transfer.reload
    end

    def legs(transfer)
      [ transfer.outflow_transaction, transfer.inflow_transaction ].map { |transaction| transaction.entry.reload }
    end

    def accounts_of(transfer) = legs(transfer).map(&:account)
end
