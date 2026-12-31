require "test_helper"

class PhoneMessageTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @user.family.update_columns(currency: "PLN", timezone: "Europe/Warsaw")
    @account = accounts(:depository)
    @user.update_columns(default_account_id: @account.id)
  end

  test "keeps what came and what became of it" do
    take_bank "app" => "Revolut", "title" => "Corner Shop", "body" => "Оплата: 9,40 PLN"
    recorded = newest
    take_bank "app" => "Revolut", "title" => "Corner Shop", "body" => "Sale today"
    take_bank "app" => "Revolut", "title" => "Corner Shop", "body" => "Оплата: много"

    assert_equal [ "recorded", "Corner Shop", "Оплата: 9,40 PLN" ], [ recorded.status, recorded.entry.name, recorded.content["body"] ]
    assert_equal %w[refused ignored recorded], @user.phone_messages.newest_first.limit(3).pluck(:status)
    assert_match "много", newest.reply
    assert_match "body: Оплата: много", newest.to_text
  end

  test "keeps a payment sent by Wallet" do
    content = { amount: "9,40 zł", merchant: "Corner Shop" }
    assert PhoneMessage.take("wallet", QuickEntry.new(user: @user, **content), content)

    assert_equal [ "recorded", "Wallet", "Corner Shop" ], [ newest.status, newest.app, newest.entry.name ]
  end

  test "keeps what the app broke down on" do
    BankNotification.any_instance.stubs(:save).raises(ArgumentError)

    assert_raises(ArgumentError) { take_bank "app" => "Revolut", "body" => "Hello" }
    assert_equal [ "failed", "Hello" ], [ newest.status, newest.content["body"] ]
  end

  test "outlives the operation" do
    take_bank "app" => "Revolut", "title" => "Corner Shop", "body" => "Оплата: 9,40 PLN"
    newest.entry.destroy!

    assert_nil newest.entry
  end

  test "a BLIK payment waits until it is filled in or dismissed" do
    2.times { |i| take_blik(i.minutes.ago) }
    first, second = @user.phone_messages.unfinished.newest_first.to_a

    entry = @account.entries.create!(name: "Lunch", date: Date.current, amount: 20, currency: "PLN", entryable: Transaction.new)
    PhoneMessage.settle(first.id, user: users(:family_member), entry: entry)
    assert_equal 2, @user.phone_messages.unfinished.count

    PhoneMessage.settle(first.id, user: @user, entry: entry)
    second.dismiss!
    assert_empty @user.phone_messages.unfinished
    assert_equal entry, first.reload.entry
  end

  test "one BLIK notification sent twice waits once" do
    at = Time.current
    2.times { take_blik(at) }

    assert_equal 1, @user.phone_messages.unfinished.count
    assert_equal 2, @user.phone_messages.count
  end

  private
    def take_bank(content)
      PhoneMessage.take("bank", BankNotification.new(user: @user, **content.symbolize_keys), content)
    end

    def take_blik(time)
      take_bank "app" => "Millennium", "title" => "", "body" => "Potwierdź transakcję BLIK", "date" => time.iso8601
    end

    def newest
      @user.phone_messages.newest_first.first
    end
end
