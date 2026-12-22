class RecurringTransaction
  # Sends one push before each due date of a bill that has a reminder on, to every device of
  # the family members who can see the bill. Unlike insight alerts, the text names the bill
  # and the amount: that is the whole point of it.
  class Reminder
    # The phone may be off when it is sent.
    TTL = 1.day.to_i

    attr_reader :family

    def initialize(family)
      @family = family
    end

    # Returns the number of bills somebody was reminded of.
    def run!
      return 0 unless WebPushSubscription.channel_ready?

      family.recurring_transactions.active.with_reminder.count { |bill| remind(bill) }
    end

    private
      def remind(bill)
        occurrence = next_unpaid(bill)
        return false if occurrence.nil?

        due_on = occurrence.effective_due_on
        return false if bill.matcher_hints["reminded_for"] == due_on.iso8601

        results = devices_for(bill).map { |device| deliver(device, bill, occurrence) }
        # Undelivered reminders are tried again the next day, until the due date passes.
        return false unless results.include?(:accepted)

        bill.update_columns(matcher_hints: bill.matcher_hints.merge("reminded_for" => due_on.iso8601))
        true
      end

      def next_unpaid(bill)
        bill.recurring_occurrences.open_status
            .where("#{RecurringOccurrence::EFFECTIVE_DUE_ON_SQL} BETWEEN ? AND ?", Date.current, Date.current + bill.notify_days_before)
            .order(:due_on).first
      end

      def devices_for(bill)
        WebPushSubscription.includes(:user, :session).where(user: family.users.with_preview_features).select do |device|
          device.eligible? && RecurringTransaction.accessible_by(device.user).exists?(bill.id)
        end
      end

      def deliver(device, bill, occurrence)
        result = WebPush::Client.new.deliver(subscription: device, payload: payload(bill, occurrence), ttl: TTL)
        device.destroy! if result == :gone
        result
      rescue WebPush::Client::TransientError
        :failed
      end

      def payload(bill, occurrence)
        I18n.with_locale(family.locale) do
          {
            title: I18n.t("recurring_automation.reminder.title", name: bill.display_name),
            body: I18n.t("recurring_automation.reminder.body",
              amount: occurrence.resolved_expected_amount_money.format,
              date: I18n.l(occurrence.effective_due_on, format: I18n.t("recurring_automation.reminder.date_format"))),
            tag: "bill-#{occurrence.id}",
            data: { path: "/bills" }
          }
        end
      end
  end
end
