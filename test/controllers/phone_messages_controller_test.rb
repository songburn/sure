require "test_helper"

class PhoneMessagesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @blik = PhoneMessage.create!(user: @user, source: "bank", status: "blik", content: { app: "Millennium", body: "Potwierdź transakcję BLIK" }.stringify_keys)
  end

  test "lists one's own messages" do
    PhoneMessage.create!(user: @user, source: "wallet", status: "refused", reply: "Not saved", content: { "amount" => "abc", "merchant" => "Corner <b>Shop" })
    PhoneMessage.create!(user: users(:family_member), source: "wallet", content: { "merchant" => "Secret present" })
    get phone_messages_path

    assert_response :success
    assert_select "article", 2
    assert_match "Corner &lt;b&gt;Shop", response.body
    assert_no_match "Secret present", response.body
  end

  test "a payment without its amount stands over the list of operations" do
    get transactions_path
    assert_select "[data-unfinished='#{@blik.id}'] a[href='#{new_transaction_path(phone_message_id: @blik.id)}']"

    get transactions_path(q: { start_date: "2020-01-01", end_date: "2020-01-31" })
    assert_select "[data-unfinished]", 0

    sign_in users(:family_member)
    get transactions_path
    assert_select "[data-unfinished]", 0
  end

  test "is filled in by the operation made from it" do
    @blik.update_columns(created_at: 3.days.ago)
    get new_transaction_path(phone_message_id: @blik.id)
    assert_select "input[name=phone_message_id][value='#{@blik.id}']"
    assert_select "input[name='entry[date]'][value='#{3.days.ago.to_date}']"

    post transactions_path, params: { phone_message_id: @blik.id, entry: {
      account_id: accounts(:depository).id, name: "Lunch", date: Date.current, currency: "USD", amount: 20,
      nature: "outflow", entryable_type: "Transaction", entryable_attributes: { category_id: "" }
    } }

    assert_equal "Lunch", @blik.reload.entry.name
    assert_empty @user.phone_messages.unfinished
  end

  test "goes from the list but stays among the messages" do
    assert_no_difference("PhoneMessage.count") { delete phone_message_path(@blik) }
    assert_empty @user.phone_messages.unfinished

    delete phone_message_path(@blik)
    assert_response :not_found
  end

  test "is not somebody else's to delete" do
    sign_in users(:family_member)
    delete phone_message_path(@blik)

    assert_response :not_found
    assert_nil @blik.reload.settled_at
  end
end
