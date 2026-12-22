require "test_helper"

class RecurringAutomationTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => true))
    @family = @user.family
  end

  test "a new bill is a subscription recorded automatically, with a reminder" do
    get new_recurring_transaction_path
    assert_select "input[type=checkbox][name=?]", "recurring_transaction[auto_record]"
    assert_select "input[type=checkbox][name=?]", "recurring_transaction[remind]"
    assert_select "select[name=?] option[value=subscription]", "recurring_transaction[bill_type]"

    post recurring_transactions_path, params: { recurring_transaction: {
      name: "Music", amount: "45.99", account_id: accounts(:depository).id, first_due_on: Date.current.iso8601,
      frequency_preset: "monthly", bill_type: "subscription", auto_record: "1", remind: "1"
    } }

    bill = @family.recurring_transactions.find_by!(name: "Music")
    assert bill.typed_subscription? && bill.auto_record? && bill.remind
  end

  test "Russian shows the due day as a plain number" do
    assert_equal "29", I18n.with_locale(:ru) { 29.ordinalize }
    assert_equal "29th", I18n.with_locale(:en) { 29.ordinalize }
  end

  test "the switches can be changed on an existing bill and keep its other settings" do
    bill = recurring_transactions(:netflix_subscription)
    bill.update!(matcher_hints: { "name_aliases" => [ "NFLX" ] })

    patch recurring_transaction_path(bill), params: { recurring_transaction: { auto_record: "1", remind: "1" } }
    assert bill.reload.auto_record? && bill.remind
    assert_equal [ "NFLX" ], bill.matcher_hints["name_aliases"]

    patch recurring_transaction_path(bill), params: { recurring_transaction: { auto_record: "0", remind: "0" } }
    assert_not bill.reload.auto_record? || bill.remind
    assert_equal [ "NFLX" ], bill.matcher_hints["name_aliases"]
  end
end
