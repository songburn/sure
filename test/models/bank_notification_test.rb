require "test_helper"

# The sums, shops and card numbers are made up; the wordings are those of the banks.
class BankNotificationTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @family.update_columns(currency: "PLN", timezone: "Europe/Warsaw")
    @account = accounts(:depository)
    @user.update_columns(default_account_id: @account.id)
    @family.recurring_transactions.destroy_all
    travel_to Time.zone.local(2026, 11, 18, 14, 30)
  end

  test "reads a Revolut payment with its shop" do
    notification = revolut("Corner Shop", "🛒 Оплата: 1 045,20 PLN\nБаланс «PLN»: 100,00 PLN")

    assert_equal :recorded, notification.status
    assert_equal [ "Corner Shop", BigDecimal("1045.2"), "PLN", Date.new(2026, 11, 18) ], entry_of(notification)
    assert_equal "Corner Shop", notification.entry.transaction.merchant.name
    assert_match "Corner Shop", notification.message
  end

  test "reads a Revolut payment that offers to split the bill" do
    {
      "🛒 Оплата 48 PLN. Нажмите, чтобы разделить этот счет" => [ 48, "PLN" ],
      "🍽️ Оплата 1 045,20 PLN. Нажмите, чтобы разделить этот счет\nБаланс «PLN»: 100,00 PLN" => [ BigDecimal("1045.2"), "PLN" ],
      "Оплата 7,50 $. Нажмите, чтобы разделить этот счет" => [ BigDecimal("7.5"), "USD" ],
      "Оплата 31,60 PLN" => [ BigDecimal("31.6"), "PLN" ]
    }.each do |body, amount|
      notification = revolut("Corner Cafe", body)

      assert_equal :recorded, notification.status, body
      assert_equal [ "Corner Cafe", *amount ], entry_of(notification).first(3)
    end
  end

  test "keeps the currency of a Revolut payment" do
    assert_equal [ "Robot", BigDecimal("7.5"), "USD" ], entry_of(revolut("Robot", "⚒️ Оплата: 7,50 $\nБаланс «USD»: 1,00 $")).first(3)
  end

  test "reads a Millennium payment in Polish and in English, without a shop" do
    [ millennium_pl("1 234,56"), millennium_en("1,234.56") ].each do |notification|
      assert_equal :recorded, notification.status
      assert_equal [ "No name", BigDecimal("1234.56"), "PLN" ], entry_of(notification).first(3)
      assert_equal "Millennium, 14:30", notification.entry.notes
      assert_nil notification.entry.transaction.merchant
      travel 1.hour
    end
  end

  test "reads a payment with invisible marks and decomposed letters" do
    notification = send_in("Millennium", "Bank Millennium", "Płatność kartą debetową: Kwota: -8,15\u00A0PLN, Karta:Visa **** 1111, Data: 18/11/2026 14:30".unicode_normalize(:nfd))

    assert_equal BigDecimal("8.15"), notification.entry.amount
  end

  test "leaves everything else alone" do
    assert_no_difference "Entry.count" do
      [
        [ "Revolut", "Напоминание об оплате", "Платеж Robot на сумму 19.99 PLN запланирован на завтра" ],
        [ "Revolut", "Карта авторизована", "Ваша карта авторизована для будущих платежей в Robot" ],
        [ "Revolut", "Торговый сигнал BTC: +5.1%", "Биткоин дорожает" ],
        [ "Revolut", "", "Оплата: 19,99 PLN" ],
        [ "Revolut", "", "Оплата 19,99 PLN. Нажмите, чтобы разделить этот счет" ],
        [ "Revolut", "Robot", "Оплата 19,99 PLN отклонена" ],
        [ "Revolut", "Robot", "Оплата 19,99 PLN запланирована на завтра. Нажмите, чтобы посмотреть" ],
        [ "Millennium", "Bank Millennium", "Konto dla dziecka, a dla Ciebie 200 zł" ],
        [ "Millennium", "Bank Millennium", "Debit card payment: Amount: 31.00 PLN, Card: Visa **** 1111, Date:18/11/2026 14:30" ],
        [ "Millennium", "Bank Millennium", "Karta Visa o numerze **** 1111 jest nieaktywna." ],
        [ "Shop", "Corner Shop", "Оплата: 19,99 PLN" ],
        [ nil, nil, nil ]
      ].each do |app, title, body|
        notification = send_in(app, title, body)
        assert_equal [ :ignored, nil ], [ notification.status, notification.message ], body
      end
    end
  end

  test "reminds of a BLIK payment, wherever the text is" do
    assert_no_difference "Entry.count" do
      [
        [ "", "Potwierdź transakcję BLIK" ],
        [ "Potwierdź transakcję BLIK", "" ],
        [ "Bank Millennium", "Tap here to confirm BLIK transaction with PIN" ]
      ].each do |title, body|
        notification = send_in("Millennium", title, body)
        assert_equal :blik, notification.status
        assert_match "BLIK", notification.message
      end
    end
  end

  test "refuses a payment with an amount it cannot read" do
    assert_no_difference "Entry.count" do
      notification = build("Revolut", "Shop", "Оплата: 12 PLN отклонена")
      assert_not notification.save
      assert notification.errors.any?
    end
  end

  test "completes what Wallet has recorded and says nothing" do
    wallet = pay_with_wallet("36,40 zł", "Corner Shop")
    travel 40.seconds

    assert_no_difference "Entry.count" do
      notification = millennium_pl("36,40")
      assert_equal [ :known, nil, wallet ], [ notification.status, notification.message, notification.entry ]
    end
    assert_equal "Corner Shop", wallet.reload.name
  end

  test "equal payments in a row stay as many as they were" do
    2.times { pay_with_wallet("3,40 zł", "Bus") }
    2.times do
      travel 5.seconds
      assert_equal :known, millennium_pl("3,40").status
    end
    travel 5.seconds

    assert_equal :recorded, millennium_pl("3,40").status
    assert_equal 3, @account.entries.where(amount: BigDecimal("3.4"), currency: "PLN").count
  end

  test "a payment of another time, amount or person is another payment" do
    pay_with_wallet("36,40 zł", "Corner Shop")
    pay_with_wallet("50,00 zł", "Corner Shop", user: other_person)

    assert_equal :recorded, millennium_pl("36,41").status
    assert_equal :recorded, millennium_pl("50,00").status
    travel 11.minutes
    assert_equal :recorded, millennium_pl("36,40").status
  end

  test "Wallet that comes late names the shop" do
    entry = millennium_pl("36,40").entry
    travel 3.minutes

    assert_no_difference("Entry.count") { assert_equal entry, pay_with_wallet("36,40 zł", "Corner Shop", notes: "Apple Pay") }
    entry.reload
    assert_equal [ "Corner Shop", "Apple Pay", "Corner Shop" ], [ entry.name, entry.notes, entry.transaction.merchant.name ]
    assert_difference("Entry.count", 1) { pay_with_wallet("36,40 zł", "Corner Shop") }
  end

  test "says nothing when Wallet tells of the payment in a moment" do
    {
      build("Millennium", "Bank Millennium", "Debit card payment: Amount: -36.40 PLN, Card: Visa **** 1111, Date:18/11/2026 14:30") => "36,40 zł",
      build("Revolut", "Corner Shop", "Оплата: 50,00 PLN") => "50,00 zł"
    }.each do |notification, amount|
      notification.wallet_wait = 10.seconds
      polls = 0
      wallet = -> { pay_with_wallet(amount, "Corner Shop") }
      notification.define_singleton_method(:sleep) { |_| wallet.call if (polls += 1) == 3 }

      assert_difference("Entry.count", 1) { assert notification.save }
      assert_equal [ :recorded, nil, 3 ], [ notification.status, notification.message, polls ]
      assert_equal "Corner Shop", notification.entry.reload.name
    end
  end

  test "speaks after the wait when Wallet has nothing to tell" do
    notification = build("Revolut", "Corner Shop", "Оплата: 50,00 PLN")
    notification.wallet_wait = 10.seconds
    notification.expects(:sleep).times(20)

    assert notification.save
    assert_match "Corner Shop", notification.message
  end

  test "does not wait when there is nothing to hold back" do
    pay_with_wallet("36,40 zł", "Corner Shop")
    [
      build("Millennium", "Bank Millennium", "Debit card payment: Amount: -36.40 PLN, Card: Visa **** 1111, Date:18/11/2026 14:30"),
      build("Millennium", "Bank Millennium", "Potwierdź transakcję BLIK"),
      build("Millennium", "Bank Millennium", "Make the app your own!")
    ].each do |notification|
      notification.wallet_wait = 10.seconds
      notification.expects(:sleep).never
      assert notification.save
    end
  end

  test "Wallet that comes late leaves alone what the person has written" do
    entry = millennium_pl("36,40").entry
    entry.update!(name: "Present", notes: "For Ann")
    travel 1.minute
    pay_with_wallet("36,40 zł", "Corner Shop", notes: "Apple Pay")

    assert_equal [ "Present", "For Ann" ], [ entry.reload.name, entry.notes ]
  end

  test "a notification sent twice is one payment" do
    first = revolut("Bus", "Оплата: 3,40 PLN")
    travel 1.minute

    assert_no_difference "Entry.count" do
      again = send_in("Revolut", "Bus", "Оплата: 3,40 PLN", date: 1.minute.ago.iso8601)
      assert_equal [ :known, nil, first.entry ], [ again.status, again.message, again.entry ]
    end
    assert_equal :recorded, revolut("Bus", "Оплата: 3,40 PLN").status
  end

  test "goes by the time of the notification, or by now when it makes no sense" do
    late = send_in("Revolut", "Bus", "Оплата: 3,40 PLN", date: "2026-11-17T23:59:30+01:00")
    assert_equal Date.new(2026, 11, 17), late.entry.date

    [ "18 нояб. 2026 г., 14:30", "", nil, "2020-01-01T10:00:00+01:00" ].each_with_index do |date, i|
      assert_equal Date.new(2026, 11, 18), send_in("Revolut", "Bus", "Оплата: #{i + 10},00 PLN", date: date).entry.date
    end
  end

  test "finds what the person has typed that day" do
    typed = @account.entries.create!(name: "Lunch", date: Date.current, amount: 20, currency: "PLN", entryable: Transaction.new)
    QuickEntry::Reports.new(typed.transaction).add("person", user: @user)
    travel 3.hours

    notification = millennium_pl("20,00")
    assert_equal [ :known, typed ], [ notification.status, notification.entry ]
    assert_match "Lunch", notification.message
    travel 1.minute
    assert_equal :recorded, millennium_pl("20,00").status
  end

  test "does not take what somebody else has typed for its payment" do
    typed = @account.entries.create!(name: "Lunch", date: Date.current, amount: 20, currency: "PLN", entryable: Transaction.new)
    QuickEntry::Reports.new(typed.transaction).add("person", user: other_person)

    assert_equal :recorded, millennium_pl("20,00").status
  end

  test "corrects the amount of a subscription recorded in the morning" do
    subscribe("Video Premium", 59)
    recorded = record_due.sole
    travel 4.hours

    assert_no_difference "Entry.count" do
      notification = revolut("Video", "Оплата: 63,99 PLN")
      assert_equal [ :recorded, recorded ], [ notification.status, notification.entry ]
      assert_match "Video Premium", notification.message
    end
    assert_equal BigDecimal("63.99"), recorded.reload.amount
    assert_equal BigDecimal("63.99"), recorded.recurring_allocations.sole.allocated_amount
    assert recorded.recurring_allocations.sole.recurring_occurrence.paid?
  end

  test "pays a subscription before the morning's recording" do
    subscribe("Cloud", BigDecimal("11.49"))

    notification = revolut("Fruit", "Оплата: 11,49 PLN")
    assert_equal "Cloud", notification.entry.name
    assert notification.entry.recurring_allocations.sole.recurring_occurrence.paid?
    assert_empty record_due
    travel 1.minute
    assert_equal "Fruit", revolut("Fruit", "Оплата: 11,49 PLN").entry.name
  end

  test "another shop with a similar amount does not pay a subscription" do
    subscribe("Cloud", BigDecimal("11.49"))

    assert_equal "Corner Shop", revolut("Corner Shop", "Оплата: 11,50 PLN").entry.name
    assert_equal 1, record_due.size
  end

  private
    def build(app, title, body, date: Time.current.iso8601)
      BankNotification.new(user: @user, app: app, title: title, body: body, date: date)
    end

    def send_in(...)
      build(...).tap { |notification| assert notification.save, notification.errors.full_messages.to_s }
    end

    def revolut(shop, body)
      send_in("Revolut", shop, body)
    end

    def millennium_pl(amount)
      send_in("Millennium", "Bank Millennium", "Płatność kartą debetową: Kwota: -#{amount} PLN, Karta:Visa Millennium 360 **** **** **** 1111, Data: 18/11/2026 14:30")
    end

    def millennium_en(amount)
      send_in("Millennium", "Bank Millennium", "Debit card payment: Amount: -#{amount} PLN, Card: Visa Millennium 360 **** **** **** 1111, Date:18/11/2026 14:30")
    end

    def pay_with_wallet(amount, merchant, user: @user, notes: nil)
      quick_entry = QuickEntry.new(user: user, amount: amount, merchant: merchant, notes: notes)
      assert quick_entry.save, quick_entry.errors.full_messages.to_s
      quick_entry.entry
    end

    def other_person
      users(:family_member).tap do |member|
        member.update_columns(default_account_id: @account.id)
        @account.account_shares.where(user: member).destroy_all
        @account.account_shares.create!(user: member, permission: "full_control")
      end
    end

    def subscribe(name, amount)
      @family.recurring_transactions.create!(
        account: @account, name: name, amount: amount, currency: "PLN", manual: true, bill_type: "subscription",
        expected_day_of_month: Date.current.day, last_occurrence_date: 1.month.ago.to_date,
        next_expected_date: Date.current, status: "active", auto_record: true
      ).tap { |bill| RecurringTransaction::OccurrenceGenerator.new(bill).generate! }
    end

    def record_due
      RecurringTransaction::AutoRecorder.new(@family).run!
    end

    def entry_of(notification)
      entry = notification.entry.reload
      [ entry.name, entry.amount, entry.currency, entry.date ]
    end
end
