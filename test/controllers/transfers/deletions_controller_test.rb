require "test_helper"

class Transfers::DeletionsControllerTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @from = accounts(:depository)
    @to = accounts(:investment)
    @transfer = create_transfer
  end

  test "deletes both operations and the fees, and syncs both accounts" do
    ids = @transfer.all_entries.map(&:id)
    assert_equal 3, ids.size

    assert_difference -> { Transfer.count } => -1, -> { Entry.count } => -3, -> { Transaction.count } => -3 do
      post transfer_deletion_url(@transfer)
    end

    assert_redirected_to transactions_url
    assert_equal I18n.t("transfers.deletions.create.success"), flash[:notice]
    assert_empty Entry.where(id: ids)
    assert @from.syncs.visible.exists?
    assert @to.syncs.visible.exists?
  end

  test "the balance returns to what it was before the transfer" do
    before = materialized_balance(@from) { @transfer.destroy_with_entries! }
    create_transfer
    with_transfer = materialized_balance(@from)

    assert_equal 105, before - with_transfer

    post transfer_deletion_url(Transfer.order(:created_at).last)

    assert_equal before, materialized_balance(@from)
  end

  test "refuses while one of the accounts is not the user's to change" do
    @to.update!(owner: users(:family_member))

    assert_no_difference [ "Transfer.count", "Entry.count" ] do
      post transfer_deletion_url(@transfer)
    end

    assert_equal I18n.t("accounts.not_authorized"), flash[:alert]
  end

  test "does not find another family's transfer" do
    sign_in users(:empty)

    assert_no_difference "Entry.count" do
      post transfer_deletion_url(@transfer)
    end

    assert_response :not_found
  end

  test "unlinking keeps both operations" do
    assert_difference -> { Transfer.count } => -1, -> { Entry.count } => -1 do # the fee goes, as before
      delete transfer_url(@transfer)
    end
  end

  test "the window offers both, and names what a deletion takes" do
    get transfer_url(@transfer)

    assert_response :success
    assert_select "form[action=?] input[name=_method][value=delete]", transfer_path(@transfer)
    assert_select "form[action=?]", transfer_deletion_path(@transfer) do |form|
      assert_includes form.to_s, @from.name
      assert_includes form.to_s, @to.name
    end
  end

  test "the window of a suggested match only offers to unlink" do
    @transfer.update!(status: "pending")

    get transfer_url(@transfer)

    assert_select "form[action=?]", transfer_deletion_path(@transfer), count: 0
  end

  test "deleting one half deletes the other" do
    entry = @transfer.inflow_transaction.entry

    assert_difference -> { Transfer.count } => -1, -> { Entry.count } => -3 do
      delete transaction_url(entry)
    end

    assert @from.syncs.visible.exists?
    assert @to.syncs.visible.exists?
  end

  test "deleting one half leaves the other when it is not the user's to delete" do
    @to.update!(owner: users(:family_member))

    delete transaction_url(@transfer.outflow_transaction.entry)

    assert_not Entry.exists?(@transfer.outflow_transaction.entry.id)
    assert Entry.exists?(@transfer.inflow_transaction.entry.id)
  end

  test "deleting one side of a suggested match leaves the other" do
    @transfer.update!(status: "pending")

    delete transaction_url(@transfer.outflow_transaction.entry)

    assert Entry.exists?(@transfer.inflow_transaction.entry.id)
  end

  test "deleting a fee keeps the transfer" do
    assert_no_difference "Transfer.count" do
      assert_difference "Entry.count", -1 do
        delete transaction_url(@transfer.fee_transactions.first.entry)
      end
    end
  end

  test "bulk deletion takes the other half along, whether or not it is selected" do
    other = create_transfer
    ids = [ @transfer.outflow_transaction.entry.id, *other.all_entries.map(&:id) ]

    assert_difference -> { Transfer.count } => -2, -> { Entry.count } => -6 do
      post transactions_bulk_deletion_url, params: { bulk_delete: { entry_ids: ids } }
    end

    assert_equal "6 transactions deleted", flash[:notice]
  end

  test "a part of a split is not deleted with its transfer" do
    parent = create_transaction(account: @from, amount: 100, name: "Mixed")
    part = parent.split!([ { name: "Invested", amount: 60 }, { name: "Spent", amount: 40 } ]).first
    inflow = create_transaction(account: @to, amount: -60)
    transfer = Transfer.create!(outflow_transaction: part.transaction, inflow_transaction: inflow.transaction, status: "confirmed")

    assert_no_difference "Entry.count" do
      post transfer_deletion_url(transfer)
    end
  end

  private
    def create_transfer
      Transfer::Creator.new(family: @user.family, source_account_id: @from.id, destination_account_id: @to.id,
                            date: Date.current, amount: 100, source_fee_amount: 5).create
    end

    def materialized_balance(account)
      yield if block_given?
      Balance::Materializer.new(account.reload, strategy: :forward).materialize_balances
      account.reload.balance
    end
end
