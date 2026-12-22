# Automatic recording became the default for subscriptions; switch it on for the ones already
# there (RecurringTransaction::Automation). Only payments due from today on are written.
class RecordExistingSubscriptionsAutomatically < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL.squish
      UPDATE recurring_transactions
      SET matcher_hints = jsonb_build_object('schedule_pinned_at', to_jsonb(now()))
                          || matcher_hints
                          || jsonb_build_object('auto_record_from', to_char(CURRENT_DATE, 'YYYY-MM-DD')),
          updated_at = now()
      WHERE bill_type = 'subscription'
        AND status = 'active'
        AND account_id IS NOT NULL
        AND destination_account_id IS NULL
        AND jsonb_typeof(matcher_hints) = 'object'
        AND matcher_hints ->> 'auto_record_from' IS NULL
    SQL
  end

  # Which ones were switched on here and which by the family is not known.
  def down
  end
end
