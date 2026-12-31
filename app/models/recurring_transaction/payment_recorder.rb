class RecurringTransaction
  # Writes the operation that pays an occurrence: the ledger entry with the bill's name, amount and
  # category, linked to the occurrence, which closes it. Both the automatic recording and the
  # button «Paid» go through here.
  #
  # Call it under the occurrence's lock.
  class PaymentRecorder
    attr_reader :occurrence, :account

    def initialize(occurrence, account: occurrence.recurring_transaction.account)
      @occurrence = occurrence
      @account = account
    end

    # A transfer between own accounts is two entries, not an expense.
    def possible?
      account.present? && !bill.transfer? && bill.destination_account_id.nil?
    end

    # @return [RecurringAllocation]
    def record!(date:, source:, amount: occurrence.remaining_amount)
      entry = account.entries.create!(
        name: bill.display_name,
        date: date,
        amount: bill.amount.negative? ? -amount : amount,
        currency: occurrence.currency,
        entryable: Transaction.new(category_id: bill.category_id, merchant_id: bill.merchant_id)
      )
      # The bill's own category wins over the family's rules.
      entry.transaction.lock_attr!(:category_id) if bill.category_id

      Allocator.new(occurrence).allocate!(entry: entry, source: source, paid_on: entry.date)
    end

    private
      def bill
        occurrence.recurring_transaction
      end
  end
end
