class RecurringTransaction
  # What a person says about one occurrence: it is paid, this operation paid it, or it is passed
  # over. Each can be taken back whole.
  class ManualPayment
    # In an allocation's match_signals: its operation was written by «Paid», so taking the payment
    # back deletes the operation too. One that was only linked is never deleted.
    RECORDED = "recorded_by_hand".freeze
    # There as well: a person picked the operation. Taking that back leaves no question behind.
    PICKED = "picked_by_hand".freeze

    # An operation written for the payment has nothing to be parted from: it is deleted instead, or
    # the automatic recording would write it anew beside it.
    def self.detachable?(allocation)
      allocation.allocation_confirmed? && allocation.entry_id.present? &&
        !allocation.match_signals.to_h.key?(RECORDED) &&
        !(allocation.from_auto_matched? && allocation.match_signals.blank?)
    end

    attr_reader :occurrence, :user

    def initialize(occurrence, user:)
      @occurrence = occurrence
      @user = user
    end

    # Whether «Paid» writes an operation, or only marks the occurrence.
    def writes_entry?
      recorder.possible? && occurrence.remaining_amount.positive?
    end

    # Safe to send again: an occurrence that is no longer open is left alone.
    def pay!
      entry = nil
      occurrence.with_lock do
        next unless occurrence.scheduled?

        if writes_entry?
          allocation = recorder.record!(date: Date.current, source: "user_confirmed")
          allocation.update!(match_signals: { RECORDED => true })
          entry = allocation.entry
        end
        # There was nothing to write, or it is still short of the amount: a person says it is paid.
        allocator.mark_paid! if occurrence.reload.scheduled?
      end
      return unless entry

      entry.sync_account_later
      entry.apply_immediate_rules_later
    end

    # Yes, this operation is the payment, whatever it amounted to: a cycle it is the only payment of
    # is closed even when it falls short.
    # @param categorize [Boolean] whether the person may set the operation's category
    def accept!(allocation, categorize:)
      occurrence.with_lock do
        allocator.confirm_suggestion!(allocation, categorize: categorize)
        close_with_only_payment
      end
    end

    # A person found the operation themselves.
    # @param categorize [Boolean] whether the person may set the operation's category
    # @raise [Allocator::OverAllocationError, Allocator::MissingRateError]
    def link!(entry, categorize:)
      occurrence.with_lock do
        next unless occurrence.scheduled?

        # What was said or guessed about the operation before no longer counts.
        rejections_of(entry).delete_all
        RecurringAllocation.suggested.where(entry: entry).delete_all
        allocator.allocate!(entry: entry, categorize: categorize).update!(match_signals: { PICKED => true })
        close_with_only_payment
      end
    end

    # That operation is no payment of this bill. It stays, the cycle waits for its payment again, and
    # the matcher does not link the two a second time.
    def detach!(allocation)
      occurrence.with_lock do
        next unless self.class.detachable?(allocation)

        rejections_of(allocation.entry).first_or_create!
        drop(allocation)
        wait_again
      end
    end

    def skip!
      occurrence.with_lock { occurrence.skip! if occurrence.scheduled? }
    end

    # Only what can be taken back whole: an occurrence reopened with its payment still there would
    # be paid in full and overdue at once.
    def undoable?
      occurrence.skipped? || (occurrence.paid? && by_hand.any?)
    end

    def undo!
      accounts = []
      occurrence.with_lock do
        next unless undoable?

        by_hand.each { |allocation| accounts.concat(take_back(allocation)) }
        wait_again
      end
      accounts.uniq.each(&:sync_later)
    end

    private
      def recorder
        @recorder ||= PaymentRecorder.new(occurrence, account: occurrence.recurring_transaction.account || user.default_account_for_transactions)
      end

      def allocator
        Allocator.new(occurrence)
      end

      def by_hand
        occurrence.allocations.confirmed.includes(:entry).reject(&:from_auto_matched?)
      end

      # @return [Array<Account>] the accounts an operation was deleted from
      def take_back(allocation)
        entry = allocation.entry
        if entry.nil? || allocation.match_signals.key?(PICKED)
          drop(allocation)
        elsif allocation.match_signals.key?(RECORDED)
          allocation.destroy!
          return Transfer.delete_entry!(entry, user: user).map(&:account)
        else
          # The question whether this operation is the payment comes back.
          allocation.update!(state: "suggested", source: "auto_matched")
        end
        []
      end

      # Linking by hand taught the bill the operation's name (Allocator#learn_from_manual_attach!).
      # Kept, it would link the next operation of that name.
      def drop(allocation)
        series = occurrence.recurring_transaction
        aliases = Array(series.matcher_hints["name_aliases"])
        if allocation.entry && aliases.include?(allocation.entry.name)
          series.update!(matcher_hints: series.matcher_hints.merge("name_aliases" => aliases - [ allocation.entry.name ]))
        end

        allocation.destroy!
      end

      def rejections_of(entry)
        RecurringMatchRejection.where(recurring_transaction: occurrence.recurring_transaction, entry: entry)
      end

      def close_with_only_payment
        occurrence.reload
        occurrence.close!("paid", source: "user") if occurrence.scheduled? && occurrence.allocations.confirmed.one?
      end

      def wait_again
        occurrence.reload
        occurrence.reopen! unless occurrence.scheduled?
        release_amount
        # Something else may have paid it as well.
        allocator.refresh_close_state!
      end

      # Closing pins the amount. Open again, it follows the bill's price as before, unless it was
      # given an amount of its own.
      def release_amount
        pinned = occurrence.expected_amount
        occurrence.expected_amount = nil
        occurrence.expected_amount = pinned if occurrence.resolved_expected_amount != pinned
        occurrence.save!
      end
  end
end
