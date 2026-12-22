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

  test "a subscription is recorded automatically unless switched off" do
    subscribe = ->(name, **attrs) do
      post recurring_transactions_path, params: { recurring_transaction: {
        name: name, amount: "10", account_id: accounts(:depository).id, first_due_on: Date.current.iso8601,
        frequency_preset: "monthly", bill_type: "subscription", **attrs
      } }
      @family.recurring_transactions.find_by!(name: name)
    end

    assert subscribe.("Music").auto_record?
    assert_not subscribe.("Films", auto_record: "0").auto_record?
    assert_not subscribe.("Rent", bill_type: "bill").auto_record?
  end

  test "becoming a subscription switches recording on, and switched off it stays off" do
    bill = recurring_transactions(:netflix_subscription)
    bill.update_columns(bill_type: "bill", status: "active", matcher_hints: {})

    bill.reload.update!(bill_type: "subscription")
    assert bill.auto_record?

    patch recurring_transaction_path(bill), params: { recurring_transaction: { auto_record: "0" } }
    bill = RecurringTransaction.find(bill.id)
    bill.update!(notes: "Family plan")
    bill.update!(status: "inactive")
    bill.update!(status: "active")
    assert_not bill.auto_record?
  end

  test "a suggested subscription is recorded once confirmed" do
    bill = recurring_transactions(:netflix_subscription)
    bill.update_columns(bill_type: "subscription", status: "suggested", matcher_hints: {})

    post confirm_recurring_transaction_path(bill)
    assert bill.reload.auto_record?
  end

  test "the operation window offers one way to create a bill" do
    entry = entries(:transaction)

    get transaction_path(entry)
    assert_select "a[href=?]", new_recurring_transaction_path(entry_id: entry.id)
    assert_select "form[action=?]", mark_as_recurring_transaction_path(entry.transaction), count: 0

    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))
    get transaction_path(entry)
    assert_select "form[action=?]", mark_as_recurring_transaction_path(entry.transaction)
  end
end
