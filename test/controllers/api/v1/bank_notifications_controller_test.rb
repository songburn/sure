# frozen_string_literal: true

require "test_helper"

class Api::V1::BankNotificationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @user.family.update_columns(currency: "PLN", timezone: "Europe/Warsaw")
    @account = accounts(:depository)
    @user.update_columns(default_account_id: @account.id, locale: "ru")
    @user.api_keys.active.destroy_all
    @api_key = create_key("read_write")
    BankNotification.any_instance.stubs(:sleep)
  end

  test "records a payment" do
    assert_difference("@account.entries.count", 1) { notify(app: "Revolut", title: "Corner Shop", body: "🛒 Оплата: 9,99 PLN\nБаланс: 1,00 PLN") }

    assert_response :created
    transaction = Transaction.find(response.parsed_body["transaction_id"])
    assert_equal "Corner Shop", transaction.entry.name
    assert_equal "recorded", response.parsed_body["status"]
    assert_match "Corner Shop", response.parsed_body["message"]
  end

  test "asks for the shop in the user's language" do
    notify(app: "Millennium", title: "Bank Millennium", body: "Debit card payment: Amount: -9.99 PLN, Card: Visa **** 1111, Date:18/11/2026 14:30")

    assert_response :created
    assert_match "впишите его", response.parsed_body["message"]
  end

  test "leaves the message to Wallet when it comes right after the bank" do
    told = false
    BankNotification.any_instance.stubs(:sleep).with do
      told ||= QuickEntry.new(user: @user, amount: "9,99 zł", merchant: "Corner Shop").save
    end
    assert_difference("@account.entries.count", 1) do
      notify(app: "Millennium", title: "Bank Millennium", body: "Debit card payment: Amount: -9.99 PLN, Card: Visa **** 1111, Date:18/11/2026 14:30")
    end

    assert_response :created
    assert_nil response.parsed_body["message"]
    assert_nil @user.phone_messages.sole.reply
    assert_equal "Corner Shop", Transaction.find(response.parsed_body["transaction_id"]).entry.name
  end

  test "has nothing to say about an advert" do
    assert_no_difference("Entry.count") { notify(app: "Millennium", title: "Bank Millennium", body: "Make the app your own!") }

    assert_response :ok
    assert_equal({ "status" => "ignored", "message" => nil, "transaction_id" => nil }, response.parsed_body)
  end

  test "dates a payment in the family's time zone" do
    travel_to Time.utc(2026, 11, 18, 23, 30) do
      notify(app: "Revolut", title: "Bus", body: "Оплата: 3,40 PLN", date: "2026-11-19T00:29:59+01:00")
    end

    assert_equal Date.new(2026, 11, 19), Transaction.find(response.parsed_body["transaction_id"]).entry.date
  end

  test "refuses a payment it cannot read, or one with no account to go to" do
    assert_no_difference "Entry.count" do
      notify(app: "Revolut", title: "Shop", body: "Оплата: много")
      assert_response :unprocessable_entity
      assert_match "много", response.parsed_body["message"]

      @user.update_columns(default_account_id: nil)
      notify(app: "Revolut", title: "Shop", body: "Оплата: 9,99 PLN")
      assert_response :unprocessable_entity
    end
  end

  test "survives missing and malformed fields" do
    assert_no_difference "Entry.count" do
      notify
      assert_response :ok

      notify(app: { name: "Revolut" }, body: [ "Оплата: 9,99 PLN" ])
      assert_response :ok
    end
  end

  test "requires a key with write access" do
    key = create_key("read", source: "mobile")

    assert_no_difference("Entry.count") { notify(api_key: key, app: "Revolut", title: "Shop", body: "Оплата: 9,99 PLN") }
    assert_response :forbidden
  end

  test "requires authentication" do
    post api_v1_bank_notifications_url, params: { app: "Revolut", title: "Shop", body: "Оплата: 9,99 PLN" }, as: :json

    assert_response :unauthorized
  end

  private
    def notify(api_key: @api_key, **fields)
      post api_v1_bank_notifications_url, params: fields, headers: api_headers(api_key), as: :json
    end

    def create_key(scope, source: "web")
      key = ApiKey.create!(user: @user, name: "Bank #{scope}", scopes: [ scope ], display_key: "test_#{SecureRandom.hex(8)}", source:)
      Redis.new.del("api_rate_limit:#{key.id}")
      key
    end

    def api_headers(api_key)
      { "X-Api-Key" => api_key.display_key }
    end
end
