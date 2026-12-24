require "test_helper"

class Bills::RegularListTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 12, 24, 12)
    @user = users(:family_admin)
    @family = @user.family
    @family.recurring_transactions.destroy_all
  end

  test "payments are grouped, the dearest per month first" do
    series "Music", amount: 10, bill_type: "subscription"
    series "Domain", amount: 60, bill_type: "subscription", frequency: "annual"
    series "Rent", amount: 900
    series "Gym", amount: 30, status: "inactive"
    series "Dismissed", amount: 5, status: "ended"

    list = Bills::RegularList.new(@user)

    assert_equal %i[subscriptions bills paused finished], list.groups.map(&:name)
    assert_equal [ "Music", "Domain" ], list.groups.first.series.map(&:name)
    assert_equal 3, list.count
    assert_equal 915, list.monthly_total.money.amount.round(2)
    assert_equal 15, list.groups.first.total.money.amount.round(2)
    assert_equal list.yearly, list.monthly_total.money * 12
  end

  test "the subscriptions cost what Reports say they do" do
    series "Music", amount: 10, bill_type: "subscription"
    series "Domain", amount: 60, bill_type: "subscription", frequency: "annual"
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => true))

    reported = Reports::Commitments.new(@user, period: Period.last_30_days).subscriptions_monthly

    assert_equal reported, Bills::RegularList.new(@user).groups.first.total.money
  end

  test "a debt payment is a bill, a transfer between own accounts is not counted" do
    series "Card", amount: 100, destination_account: accounts(:credit_card), bill_type: "transfer"
    series "Savings", amount: 200, destination_account: accounts(:investment), bill_type: "transfer"

    list = Bills::RegularList.new(@user)

    assert_equal %i[bills transfers], list.groups.map(&:name)
    assert_equal Money.new(100, "USD"), list.monthly_total.money
    assert_nil list.groups.last.total
  end

  test "a single payment that is settled counts as finished" do
    once = series "Deposit", amount: 50, frequency: "once"
    assert_equal %i[bills], Bills::RegularList.new(@user).groups.map(&:name)

    once.recurring_occurrences.each { |occurrence| RecurringTransaction::Allocator.new(occurrence).mark_paid!(paid_on: Date.current) }
    assert_equal %i[finished], Bills::RegularList.new(@user).groups.map(&:name)
  end

  test "the next date skips a payment that is late" do
    late = series "Power", amount: 10, due: Date.new(2026, 12, 18)

    assert_equal Date.new(2027, 1, 18), Bills::RegularList.new(@user).next_date(late)
  end

  test "income and suggestions stay out" do
    series "Pay", amount: -900, bill_type: "income"
    series "Maybe", amount: 9, status: "suggested"

    assert_empty Bills::RegularList.new(@user).groups
  end

  private
    def series(name, amount:, due: Date.new(2026, 12, 28), frequency: nil, **attributes)
      record = @family.recurring_transactions.new({
        name: name, account: accounts(:depository), amount: amount, currency: "USD", dedup_scope: name,
        expected_day_of_month: due.day, anchor_date: due, last_occurrence_date: due, next_expected_date: due,
        status: "active", manual: true
      }.merge(attributes))
      RecurringTransaction::FrequencyPreset.apply(record, preset: frequency, day_of_month: due.day, month_of_year: due.month, once_on: due) if frequency
      record.save!
      record
    end
end
