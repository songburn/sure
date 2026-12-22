require "test_helper"

# Bills written into the ledger on their due date (family/PLAN.md, feature 5).
class RecurringTransaction::AutoRecorderTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @family.recurring_transactions.destroy_all
    @account = accounts(:depository)
    @category = @family.categories.create!(name: "Services")
  end

  test "writes the payment on the due date, every month, once" do
    travel_to Date.new(2026, 12, 10)
    bill = declare("Music", 45.99, Date.new(2026, 12, 16), auto_record: "1", category_id: @category.id)

    assert_empty record

    travel_to Date.new(2026, 12, 16)
    entry = record.sole
    assert_equal [ "Music", Date.new(2026, 12, 16), 45.99.to_d, "USD", @account, @category ],
      [ entry.name, entry.date, entry.amount, entry.currency, entry.account, entry.entryable.category ]
    assert bill.recurring_occurrences.find_by!(due_on: entry.date).paid?
    assert_empty record

    travel_to Date.new(2027, 1, 16)
    assert_equal Date.new(2027, 1, 16), record.sole.date
  end

  test "keeps going for years, with each month recorded once" do
    travel_to Date.new(2026, 1, 1)
    bill = declare("Internet", 90, Date.new(2026, 1, 31), auto_record: "1")
    yearly = declare("Domain", 160, Date.new(2026, 3, 3), auto_record: "1", frequency_preset: "annual")

    (Date.new(2026, 1, 1)..Date.new(2027, 6, 30)).each { |day| travel_to(day) { record } if day.day.in?([ 1, 3, 28, 30, 31 ]) }

    dates = @account.entries.where(name: "Internet").order(:date).pluck(:date)
    assert_equal 18, dates.size
    assert_equal 18, dates.map(&:beginning_of_month).uniq.size
    assert_equal [ Date.new(2026, 3, 3), Date.new(2027, 3, 3) ], @account.entries.where(name: "Domain").order(:date).pluck(:date)
    assert bill.reload.active? && yearly.reload.active?
  end

  test "a missed day is caught up with its own date" do
    travel_to Date.new(2026, 12, 10)
    declare("Music", 45.99, Date.new(2026, 12, 16), auto_record: "1")

    travel_to Date.new(2026, 12, 20)
    assert_equal Date.new(2026, 12, 16), record.sole.date
  end

  test "nothing is written for the time before the switch or during a pause" do
    travel_to Date.new(2026, 12, 1)
    bill = declare("Music", 45.99, Date.new(2026, 12, 5))

    travel_to Date.new(2026, 12, 20)
    bill.reload.update!(auto_record: "1")
    assert_empty record

    bill.mark_inactive!
    travel_to Date.new(2027, 1, 8)
    assert_empty record
    bill.mark_active!
    assert_empty record

    travel_to Date.new(2027, 2, 5)
    assert_equal Date.new(2027, 2, 5), record.sole.date
  end

  test "a payment entered by hand is not written twice" do
    travel_to Date.new(2026, 12, 10)
    declare("Music", 45.99, Date.new(2026, 12, 16), auto_record: "1")

    travel_to Date.new(2026, 12, 16)
    @account.entries.create!(name: "Music", date: Date.current, amount: 45.99, currency: "USD", entryable: Transaction.new)
    assert_empty record
  end

  test "a deleted payment does not come back" do
    travel_to Date.new(2026, 12, 16)
    declare("Music", 45.99, Date.current, auto_record: "1")
    record.sole.destroy!

    travel_to Date.new(2026, 12, 17)
    assert_empty record
  end

  test "income is written as income and a new price applies from the next payment" do
    travel_to Date.new(2026, 12, 16)
    bill = declare("Salary", 1000, Date.current, auto_record: "1", is_income: "1")
    assert_equal(-1000, record.sole.amount)

    bill.reload.update!(amount: -1200)
    travel_to Date.new(2027, 1, 16)
    assert_equal(-1200, record.sole.amount)
  end

  test "an edited price stays, whatever the payments written before it say" do
    travel_to Date.new(2026, 10, 10)
    bill = declare("Video", 40, Date.new(2026, 10, 16), auto_record: "1")
    bill.update_columns(manual: false)
    [ 10, 11, 12 ].each { |month| travel_to(Date.new(2026, month, 16)) { record } }

    travel_to Date.new(2026, 12, 20)
    bill.reload.update!(amount: 49.99)
    RecurringTransaction::Pipeline.new(@family).run!
    assert_equal 49.99.to_d, bill.reload.amount
    assert_empty bill.recurring_price_changes.where(new_amount: 40)
    assert_empty @family.recurring_transactions.suggested.where(name: "Video")

    travel_to Date.new(2027, 1, 16)
    assert_equal 49.99.to_d, record.sole.amount
  end

  test "bills without the switch are left alone" do
    travel_to Date.new(2026, 12, 16)
    declare("Music", 45.99, Date.current)
    assert_empty record
  end

  test "the bill's category survives the family's rules" do
    travel_to Date.new(2026, 12, 16)
    declare("Music", 45.99, Date.current, auto_record: "1", category_id: @category.id)

    assert record.sole.entryable.locked?(:category_id)
  end

  test "an account is required, the user's default one is taken when none is chosen" do
    bill = declare("Music", 45.99, Date.current, auto_record: "1", account_id: nil)
    assert_not bill.persisted?
    assert_includes bill.errors.full_messages, I18n.t("activerecord.errors.models.recurring_transaction.attributes.base.auto_record_needs_account")

    user = users(:family_admin)
    user.update!(default_account: @account)
    Current.session = user.sessions.create!
    assert_equal @account, declare("Music", 45.99, Date.current, auto_record: "1", account_id: nil).account
  end

  private
    def declare(name, amount, due, **attrs)
      attrs = { name: name, amount: amount.to_s, first_due_on: due.iso8601, frequency_preset: "monthly", account_id: @account.id }.merge(attrs)
      RecurringTransaction::DeclaredBill.new(family: @family, user: users(:family_admin), attrs: attrs).build
        .tap { |bill| RecurringTransaction::DeclaredBill.save(bill) }
    end

    def record
      RecurringTransaction::AutoRecorder.new(@family).run!
    end
end
