# Daily: writes the due payments of bills recorded automatically and sends the reminders
# (RecurringTransaction::Automation). "Today" is the family's own day.
class RecurringAutomationJob < ApplicationJob
  queue_as :scheduled

  LOCK_RETRY_DELAY = 5.minutes

  def perform(family_id = nil)
    return Family.find_each { |family| self.class.perform_later(family.id) } if family_id.nil?

    family = Family.find_by(id: family_id)
    return if family.nil? || family.recurring_transactions_disabled?

    Time.use_zone(family.resolved_time_zone) do
      acquired = RecurringTransaction::Pipeline.with_family_lock(family.id) do
        RecurringTransaction::AutoRecorder.new(family).run!
        RecurringTransaction::Reminder.new(family).run!
      end
      retry_job(wait: LOCK_RETRY_DELAY) unless acquired
    end
  end
end
