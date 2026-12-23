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

  test "a bill is readable and an income series is not" do
    bill = RecurringTransaction.new(amount: 20, bill_type: "bill")
    income = RecurringTransaction.new(amount: -5000, bill_type: "income")

    assert_equal "privacy-open", privacy_open_for_series(bill)
    assert_nil privacy_open_for_series(income)
  end
end
