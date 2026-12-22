require "test_helper"
require Rails.root.join("db/migrate/20261222220000_record_existing_subscriptions_automatically")

class RecordExistingSubscriptionsAutomaticallyMigrationTest < ActiveSupport::TestCase
  setup do
    @bill = recurring_transactions(:netflix_subscription)
    @bill.update_columns(bill_type: "subscription", status: "active", destination_account_id: nil, account_id: accounts(:depository).id,
                         matcher_hints: { "name_aliases" => [ "NFLX" ] })
  end

  test "switches recording on for active subscriptions and keeps their other settings" do
    migrate

    assert @bill.reload.auto_record?
    assert_in_delta Date.current, @bill.auto_record_from, 1
    assert_equal [ "NFLX" ], @bill.matcher_hints["name_aliases"]
    assert Time.zone.parse(@bill.matcher_hints["schedule_pinned_at"])
    assert @bill.valid?
  end

  test "leaves other bills, paused ones and those already recorded alone" do
    [ { bill_type: "bill" }, { status: "inactive" }, { status: "suggested" }, { account_id: nil },
      { matcher_hints: { "auto_record_from" => "2026-01-01" } } ].each do |state|
      RecurringTransaction.transaction do
        @bill.update_columns(state)
        assert_no_changes(-> { @bill.reload.matcher_hints }, state.to_s) { migrate }
        raise ActiveRecord::Rollback
      end
      @bill.reload
    end
  end

  private
    def migrate
      ActiveRecord::Migration.suppress_messages { RecordExistingSubscriptionsAutomatically.new.up }
    end
end
