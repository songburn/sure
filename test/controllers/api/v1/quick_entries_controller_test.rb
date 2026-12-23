# frozen_string_literal: true

require "test_helper"

class Api::V1::QuickEntriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:family_admin)
    @family = @user.family
    @family.update_columns(currency: "PLN", timezone: "Europe/Warsaw")
    @account = accounts(:depository)
    @user.update_columns(default_account_id: @account.id, locale: "en")

    @user.api_keys.active.destroy_all
    @api_key = create_key(@user, "read_write")
  end

  test "records an expense in the default account" do
    assert_difference "@account.entries.count", 1 do
      create_quick_entry("1 759,00 zł\nIKEA  Warszawa", notes: "Apple Pay")
    end

    assert_response :created
    entry = @account.entries.order(:created_at).last
    assert_equal BigDecimal("1759"), entry.amount
    assert_equal "PLN", entry.currency
    assert_equal "IKEA Warszawa", entry.name
    assert_equal "Apple Pay", entry.notes
    assert_nil entry.transaction.category
    assert_equal entry.entryable_id, response.parsed_body["id"]
    assert_equal "#{entry.amount_money.format} · IKEA Warszawa", response.parsed_body["message"]
  end

  test "takes the amount and the merchant in separate fields" do
    create_quick_entry(nil, amount: "9,99\u00A0zł", merchant: "Żabka", notes: "Apple Pay")

    assert_response :created
    entry = Transaction.find(response.parsed_body["id"]).entry
    assert_equal [ BigDecimal("9.99"), "PLN", "Żabka", "Apple Pay" ], [ entry.amount, entry.currency, entry.name, entry.notes ]

    create_quick_entry("Żabka", amount: "EUR 1,234.50", merchant: "Hotel")
    assert_equal [ "Hotel", "EUR", "1234.5" ], response.parsed_body.values_at("name", "currency", "amount")
  end

  test "fills in the merchant, the same one for every payment there" do
    assert_difference "@family.merchants.count", 1 do
      create_quick_entry(nil, amount: "9,99 zł", merchant: "Corner  Shop")
      create_quick_entry("5,00 zł\nCORNER SHOP")
    end

    merchant = @family.merchants.find_by!(name: "Corner Shop")
    assert_equal 2, @family.transactions.where(merchant: merchant).count
    assert_equal "CORNER SHOP", response.parsed_body["name"]
  end

  test "a payment without a merchant, or one refused, adds no merchant" do
    assert_no_difference "Merchant.count" do
      create_quick_entry("5,00 zł")
      create_quick_entry(nil, amount: "", merchant: "Corner Shop")
    end
  end

  test "a rule can replace the merchant" do
    chain = @family.merchants.create!(name: "Corner")
    rule = @family.rules.build(resource_type: "transaction", active: true, apply_immediately: true)
    rule.conditions.build(condition_type: "transaction_name", operator: "like", value: "corner")
    rule.actions.build(action_type: "set_transaction_merchant", value: chain.id)
    rule.save!

    perform_enqueued_jobs(only: ApplyImmediateRulesJob) { create_quick_entry("5,00 zł\nCorner Shop 1234") }

    assert_equal chain, Transaction.find(response.parsed_body["id"]).merchant
  end

  test "says that the phone sent no amount" do
    @user.update_columns(locale: "ru")

    assert_no_difference("Entry.count") { create_quick_entry(nil, amount: "", merchant: "Żabka") }

    assert_response :unprocessable_entity
    assert_equal "Не записано: телефон не передал сумму. Магазин: Żabka.", response.parsed_body["message"]
  end

  test "keeps a foreign payment in its own currency" do
    create_quick_entry("12,50 €\r\nCafe Berlin")

    assert_response :created
    assert_equal "EUR", response.parsed_body["currency"]
    assert_equal BigDecimal("12.5"), BigDecimal(response.parsed_body["amount"])
  end

  test "puts the expense into the trip the user is on" do
    trip = @family.trips.create!(name: "Sweden", starts_on: 1.day.ago.to_date, ends_on: 1.day.from_now.to_date, currency: "SEK")
    create_quick_entry("120 kr\nCafe Stockholm")

    assert_response :created
    assert_equal "SEK", response.parsed_body["currency"]
    assert_equal [ trip.tag ], Transaction.find(response.parsed_body["id"]).tags.to_a
  end

  test "dates the expense today in the family's time zone" do
    travel_to Time.utc(2026, 12, 22, 23, 30) do
      create_quick_entry("5,00 zł\nCafe")
    end

    assert_response :created
    assert_equal "2026-12-23", response.parsed_body["date"]
  end

  test "names an expense without a merchant" do
    create_quick_entry("5,00 zł")

    assert_response :created
    assert_equal "No name", response.parsed_body["name"]
  end

  test "applies immediate rules, including one that renames the merchant" do
    rule = @family.rules.build(resource_type: "transaction", active: true, apply_immediately: true)
    rule.conditions.build(condition_type: "transaction_name", operator: "like", value: "sbx")
    rule.actions.build(action_type: "set_transaction_name", value: "Starbucks")
    rule.save!

    perform_enqueued_jobs(only: ApplyImmediateRulesJob) { create_quick_entry("0,25 zł\nPl Sbx Warszawa For") }

    assert_response :created
    assert_equal "Starbucks", Transaction.find(response.parsed_body["id"]).entry.name
  end

  test "refuses an unreadable amount and says so in the user's language" do
    @user.update_columns(locale: "ru")

    assert_no_difference("Entry.count") { create_quick_entry("abc\nKaufland") }

    assert_response :unprocessable_entity
    assert_equal "validation_failed", response.parsed_body["error"]
    assert_equal "Не записано: не удалось прочитать сумму «abc».", response.parsed_body["message"]
  end

  test "refuses a zero amount" do
    assert_no_difference("Entry.count") { create_quick_entry("0,00 zł\nKaufland") }

    assert_response :unprocessable_entity
  end

  test "refuses missing and malformed text" do
    assert_no_difference("Entry.count") do
      post api_v1_quick_entries_url, params: {}, headers: api_headers(@api_key), as: :json
      assert_response :unprocessable_entity

      post api_v1_quick_entries_url, params: { text: { amount: 5 } }, headers: api_headers(@api_key), as: :json
      assert_response :unprocessable_entity
    end
  end

  test "requires a default account" do
    @user.update_columns(default_account_id: nil)

    assert_no_difference("Entry.count") { create_quick_entry("5,00 zł\nCafe") }

    assert_response :unprocessable_entity
    assert_match "default account", response.parsed_body["message"]
  end

  test "refuses a default account the user may only read" do
    member = users(:family_member)
    member.update_columns(default_account_id: @account.id)
    member.api_keys.active.destroy_all
    @account.account_shares.where(user: member).destroy_all
    @account.account_shares.create!(user: member, permission: "read_only")

    assert_no_difference("Entry.count") do
      create_quick_entry("5,00 zł\nCafe", api_key: create_key(member, "read_write"))
    end

    assert_response :unprocessable_entity
  end

  test "requires a key with write access" do
    read_key = create_key(@user, "read", source: "mobile")

    assert_no_difference("Entry.count") { create_quick_entry("5,00 zł\nCafe", api_key: read_key) }

    assert_response :forbidden
  end

  test "requires authentication" do
    assert_no_difference("Entry.count") do
      post api_v1_quick_entries_url, params: { text: "5,00 zł\nCafe" }, as: :json
    end

    assert_response :unauthorized
  end

  private
    def create_quick_entry(text, api_key: @api_key, **fields)
      post api_v1_quick_entries_url, params: { text:, **fields }.compact, headers: api_headers(api_key), as: :json
    end

    def create_key(user, scope, source: "web")
      key = ApiKey.create!(
        user:,
        name: "Quick entry #{scope}",
        scopes: [ scope ],
        display_key: "test_#{SecureRandom.hex(8)}",
        source:
      )
      Redis.new.del("api_rate_limit:#{key.id}")
      key
    end

    def api_headers(api_key)
      { "X-Api-Key" => api_key.display_key }
    end
end
