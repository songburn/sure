class RecurringTransaction
  # Two switches on a bill (family/PLAN.md, feature 5): write the payment into the ledger on
  # its due date, and send a push a few days before it.
  #
  # Both live in existing columns:
  # `matcher_hints["auto_record_from"]` holds the day recording was switched on, and
  # `notify_days_before` is how long before the due date to remind.
  module Automation
    extend ActiveSupport::Concern

    REMIND_DAYS_BEFORE = 7

    included do
      before_validation :auto_record_new_subscription
      before_validation :default_account_for_auto_record, if: :auto_record?
      validate :auto_record_possible, if: :auto_record?
      before_save :restart_auto_record, if: -> { auto_record? && status_changed?(to: "active") }

      scope :auto_recorded, -> { where("recurring_transactions.matcher_hints ->> 'auto_record_from' IS NOT NULL") }
      scope :not_auto_recorded, -> { where("recurring_transactions.matcher_hints ->> 'auto_record_from' IS NULL") }
      scope :with_reminder, -> { where.not(notify_days_before: nil) }
    end

    def auto_record
      auto_record_from.present?
    end
    alias_method :auto_record?, :auto_record

    def auto_record=(value)
      @auto_record_chosen = !value.nil?
      hints = matcher_hints.to_h.except("auto_record_from")
      if ActiveModel::Type::Boolean.new.cast(value)
        hints["auto_record_from"] = matcher_hints.to_h["auto_record_from"] || Date.current.iso8601
        # The payments now follow the schedule, so detection must not move it after them.
        hints["schedule_pinned_at"] ||= Time.current.iso8601
      end
      self.matcher_hints = hints
    end

    # Nothing due before this day is written, so switching recording on never fills in the past.
    def auto_record_from
      matcher_hints.to_h["auto_record_from"]&.to_date
    end

    def remind
      notify_days_before.present?
    end

    def remind=(value)
      self.notify_days_before = (notify_days_before || REMIND_DAYS_BEFORE if ActiveModel::Type::Boolean.new.cast(value))
    end

    private
      # A subscription is charged to a card on file and nothing else reports it, so recording is
      # on from the start. Only then: once switched off, it stays off.
      def auto_record_new_subscription
        return if @auto_record_chosen || auto_record? || !(active? && typed_subscription?) || destination_account_id
        return unless new_record? || bill_type_changed? || status_was == "suggested"

        self.auto_record = true if account || Current.user&.default_account_for_transactions
      end

      # "Any account" is fine for matching a payment, but a new one has to go somewhere.
      def default_account_for_auto_record
        self.account ||= Current.user&.default_account_for_transactions
      end

      def auto_record_possible
        errors.add(:base, :auto_record_needs_account) if account.nil?
        errors.add(:base, :auto_record_transfer) if destination_account_id.present?
      end

      # A resumed bill does not owe the payments that fell due while it was paused.
      def restart_auto_record
        self.matcher_hints = matcher_hints.merge("auto_record_from" => Date.current.iso8601)
      end
  end
end
