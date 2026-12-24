require "test_helper"

class InstantSavesIntegrationTest < ActionDispatch::IntegrationTest
  INSTANT = { "X-Instant-Save" => "1", "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze

  setup do
    sign_in @user = users(:family_admin)
    @entry = entries(:transaction)
  end

  test "a change that was made is answered without a page" do
    assert_difference "Entry.count", -1 do
      delete transaction_url(@entry), headers: INSTANT
    end

    assert_response :no_content
    assert_empty response.body
    assert_nil response.headers["Location"]
  end

  test "the page asked for afterwards says what was done" do
    post transactions_url, params: new_entry(name: "Bus"), headers: INSTANT
    assert_response :no_content

    get transactions_url
    assert_select "#notification-tray", text: /#{I18n.t("transactions.create.created")}/
  end

  test "a repeated operation is answered as made and recorded once" do
    params = new_entry(idempotency_key: SecureRandom.uuid)
    assert_difference "Entry.count", 1 do
      2.times { post transactions_url, params: params, headers: INSTANT }
    end
    assert_response :no_content
  end

  test "an operation that is not valid gets its form back" do
    assert_no_difference "Entry.count" do
      post transactions_url, params: new_entry(date: ""), headers: INSTANT.merge("Turbo-Frame" => "modal")
    end

    assert_response :unprocessable_entity
    assert_select "turbo-frame#modal dialog form"
  end

  test "a refusal is answered with its reason" do
    AccountPolicy.any_instance.stubs(:permits?).returns(false)
    assert_no_difference("Entry.count") { delete transaction_url(@entry), headers: INSTANT }

    assert_response :unprocessable_entity
    assert_equal "text/plain", response.media_type
    assert_equal I18n.t("accounts.not_authorized"), response.body
  end

  test "an operation that is gone is not found" do
    @entry.destroy!
    delete transaction_url(@entry), headers: INSTANT
    assert_response :not_found
  end

  test "signed out, the way to the sign-in page is kept" do
    reset!
    delete transaction_url(@entry), headers: INSTANT

    assert_redirected_to new_session_url
    assert Entry.exists?(@entry.id)
  end

  test "other requests get their pages as before" do
    delete transaction_url(@entry)
    assert_response :redirect
  end

  private
    def new_entry(**fields)
      { entry: { account_id: @entry.account_id, name: "Bus", date: Date.current, currency: "USD", amount: 5, nature: "outflow",
        entryable_type: "Transaction", entryable_attributes: { category_id: "" }, **fields } }
    end
end
