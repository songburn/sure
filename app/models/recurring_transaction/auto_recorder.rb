class RecurringTransaction
  # Writes the payment of every due bill that has automatic recording on, and marks the bill
  # paid with it. Safe to run again: a paid occurrence is never open, and a missed day is
  # caught up with the original date.
  #
  # Call it under the family's pipeline lock (Pipeline.with_family_lock).
  class AutoRecorder
    attr_reader :family

    def initialize(family)
      @family = family
    end

    # Returns the entries it wrote.
    def run!
      series = family.recurring_transactions.active.auto_recorded
                     .where(account: family.accounts.visible)
                     .includes(:account, :recurrence_rules).to_a
      return [] if series.empty?

      series.each { |bill| OccurrenceGenerator.new(bill).generate! }
      # A payment someone already entered by hand settles its bill first.
      Matcher.new(family).run!

      entries = series.flat_map { |bill| record_due(bill) }
      entries.each do |entry|
        entry.sync_account_later
        entry.apply_immediate_rules_later
      end
    end

    private
      def record_due(bill)
        due = bill.recurring_occurrences.open_status
                  .where("#{RecurringOccurrence::EFFECTIVE_DUE_ON_SQL} BETWEEN ? AND ?", bill.auto_record_from, Date.current)
                  .order(:due_on)
        due.filter_map { |occurrence| record(bill, occurrence) }
      rescue ActiveRecord::ActiveRecordError, Allocator::OverAllocationError, Allocator::MissingRateError => e
        DebugLogEntry.capture(
          category: "recurring_transactions", level: "error",
          message: "Automatic recording of a bill failed (#{e.class})", source: self.class.name,
          family: family, metadata: { recurring_transaction_id: bill.id }
        )
        []
      end

      def record(bill, occurrence)
        occurrence.with_lock do
          # A partial payment or a match waiting for review: a person has the last word.
          next unless occurrence.scheduled? && occurrence.allocations.none?

          PaymentRecorder.new(occurrence)
                         .record!(date: occurrence.effective_due_on, source: "auto_matched")
                         .entry
        end
      end
  end
end
