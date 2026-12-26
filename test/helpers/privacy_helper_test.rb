require "test_helper"

class PrivacyHelperTest < ActionView::TestCase
  include EntriesTestHelper

  setup do
    @spending = create_transaction(amount: 16)
    @salary = create_transaction(amount: -5000)
  end

  test "spending is readable and money coming in is not" do
    assert_equal "privacy-open", privacy_open_for(@spending)
    assert_nil privacy_open_for(@salary)
  end

  test "one incoming entry hides the total of all" do
    assert_nil privacy_open_for([ @spending, @salary ])
    assert_equal "privacy-open", privacy_open_for([ @spending ])
  end

  test "a transfer between own accounts is not income" do
    assert_equal "privacy-open", privacy_open_for(create_transaction(amount: -300, kind: "funds_movement"))
  end

  test "a transfer to or from a vehicle or an investment is hidden on both sides" do
    %i[vehicle investment crypto].each do |name|
      transfer = move accounts(:depository), accounts(name)
      [ transfer.outflow_transaction, transfer.inflow_transaction ].each { |leg| assert_nil privacy_open_for(leg.reload.entry), name }
    end
    assert_nil privacy_open_for(create_transaction(amount: 300, kind: "investment_contribution")), "without its other side"

    transfer = move accounts(:depository), accounts(:credit_card)
    assert_equal "privacy-open", privacy_open_for(transfer.outflow_transaction.reload.entry)
  end

  test "a hidden transfer does not hide the total of its day, which has no transfers" do
    leg = move(accounts(:depository), accounts(:vehicle)).outflow_transaction.reload.entry
    assert_equal "privacy-open", privacy_open_for([ @spending, leg ])
  end

  test "a bill is readable and an income series is not" do
    bill = RecurringTransaction.new(amount: 20, bill_type: "bill")
    income = RecurringTransaction.new(amount: -5000, bill_type: "income")

    assert_equal "privacy-open", privacy_open_for_series(bill)
    assert_nil privacy_open_for_series(income)
  end

  private
    def move(from, to)
      Transfer::Creator.new(family: from.family, source_account_id: from.id, destination_account_id: to.id, date: Date.current, amount: 300).create
    end
end
