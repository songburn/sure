require "test_helper"
require "support/web_push_test_helper"

# A push before a rare payment (family/PLAN.md, feature 5).
class RecurringTransaction::ReminderTest < ActiveSupport::TestCase
  include WebPushTestHelper

  setup do
    @family = families(:dylan_family)
    @family.recurring_transactions.destroy_all
    @user = users(:family_admin)
    enable_web_push_preview(@user)
    WebPushSubscription.stubs(:channel_ready?).returns(true)
    travel_to Time.zone.local(2026, 12, 10, 12)
    @device = register_web_push(user: @user)
    @bill = @family.recurring_transactions.new(name: "Domain", amount: 160, currency: "PLN", account: accounts(:depository),
      expected_day_of_month: 3, last_occurrence_date: Date.new(2026, 1, 3), next_expected_date: Date.new(2027, 1, 3),
      anchor_date: Date.new(2027, 1, 3), manual: true, remind: "1")
    @bill.save!
  end

  test "reminds once, a week before, with the name, the amount and the date" do
    @family.update!(locale: "ru")
    WebPush::Client.any_instance.expects(:deliver).never
    travel_to Time.zone.local(2026, 12, 26, 12)
    assert_equal 0, remind

    travel_to Time.zone.local(2026, 12, 27, 12)
    WebPush::Client.any_instance.expects(:deliver).once.with do |subscription:, payload:, ttl:|
      assert_equal @device, subscription
      assert_equal "Скоро списание: Domain", payload[:title]
      assert_match(/\A160,00.zł · 3 января\z/, payload[:body])
      assert_equal "/bills", payload[:data][:path]
      assert_operator ttl, :>, 1.hour.to_i
    end.returns(:accepted)
    assert_equal 1, remind

    travel_to Time.zone.local(2026, 12, 28, 12)
    assert_equal 0, remind
  end

  test "a reminder that did not get through is tried again the next day" do
    travel_to Time.zone.local(2026, 12, 27, 12)
    WebPush::Client.any_instance.stubs(:deliver).raises(WebPush::Client::TransientError)
    assert_equal 0, remind

    travel_to Time.zone.local(2026, 12, 28, 12)
    WebPush::Client.any_instance.stubs(:deliver).returns(:accepted)
    assert_equal 1, remind
  end

  test "a phone that is gone is forgotten" do
    travel_to Time.zone.local(2026, 12, 27, 12)
    WebPush::Client.any_instance.stubs(:deliver).returns(:gone)
    assert_equal 0, remind
    assert_not WebPushSubscription.exists?(@device.id)
  end

  test "no reminder without the switch" do
    @bill.update!(remind: "0")
    assert_nil @bill.notify_days_before

    travel_to Time.zone.local(2026, 12, 27, 12)
    WebPush::Client.any_instance.expects(:deliver).never
    assert_equal 0, remind
  end

  private
    def remind
      RecurringTransaction::Reminder.new(@family).run!
    end
end
