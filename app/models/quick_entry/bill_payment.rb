# The regular payment a bank tells of. Bills that record themselves are written in the morning of the
# due date, the bank tells of the charge when it happens, before or after that: either way it is one
# operation.
class QuickEntry::BillPayment
  # A subscription known by its name may come a few days off and at a new price.
  DAYS_BY_NAME = 3
  PRICE_CHANGE = BigDecimal("0.25")
  # Without the name (Apple charges for iCloud, some banks name no shop) only the same amount will do.
  DAYS_BY_AMOUNT = 1
  SHORTEST_NAME = 3

  Candidate = Data.define(:occurrence, :entry, :named, :difference, :days)
  private_constant :Candidate

  def initialize(account, amount:, currency:, shop:, date:)
    @account = account
    @amount = amount
    @currency = currency
    @shop = RecurringTransaction::Matcher.normalize_name(shop)
    @date = date
  end

  # @return [Entry, nil] the operation of the bill with the amount the bank named
  def settle!
    candidates.each do |candidate|
      entry = candidate.entry ? correct!(candidate) : pay!(candidate.occurrence)
      return entry if entry
    end
    nil
  end

  private
    def candidates
      return [] if @account.family.recurring_transactions_disabled?

      occurrences.filter_map { |occurrence| candidate(occurrence) }
                 .sort_by { |candidate| [ candidate.named ? 0 : 1, candidate.difference, candidate.days ] }
    end

    def occurrences
      RecurringOccurrence
        .joins(:recurring_transaction).includes(:allocations, recurring_transaction: :merchant)
        .merge(@account.family.recurring_transactions.active.outflows)
        .where(recurring_transactions: { account_id: @account.id, currency: @currency })
        .where("#{RecurringOccurrence::EFFECTIVE_DUE_ON_SQL} BETWEEN ? AND ?", @date - DAYS_BY_NAME, @date + DAYS_BY_NAME)
    end

    def candidate(occurrence)
      entry = nil
      if occurrence.scheduled? && occurrence.allocations.none?
        return unless occurrence.recurring_transaction.auto_record?
        expected = occurrence.remaining_amount
      else
        entry = only_payment_of(occurrence) or return
        expected = entry.amount
      end
      return unless expected.positive?

      named = named?(occurrence.recurring_transaction)
      difference = (@amount - expected).abs
      days = (occurrence.effective_due_on - @date).to_i.abs
      return unless named ? difference <= expected * PRICE_CHANGE : difference.zero? && days <= DAYS_BY_AMOUNT

      Candidate.new(occurrence:, entry:, named:, difference:, days:)
    end

    # An operation Wallet or the bank has told of already is another payment.
    def only_payment_of(occurrence)
      return unless occurrence.allocations.one? && occurrence.allocations.first.allocation_confirmed?

      entry = occurrence.allocations.first.entry
      return unless entry&.transaction? && entry.account_id == @account.id && entry.currency == @currency
      return if entry.split_parent? || entry.split_child?

      reports = QuickEntry::Reports.new(entry.transaction)
      entry unless reports.told_by?("wallet") || reports.told_by?("bank")
    end

    def named?(bill)
      return false if @shop.length < SHORTEST_NAME

      names = bill.known_names.to_a << RecurringTransaction::Matcher.normalize_name(bill.merchant&.name)
      names.any? do |name|
        name.length >= SHORTEST_NAME && (name.start_with?(@shop) || @shop.start_with?(name))
      end
    end

    # nil when the morning's recording got there first; the next candidate may still fit.
    def pay!(occurrence)
      occurrence.with_lock do
        next unless occurrence.scheduled? && occurrence.allocations.reload.none?

        RecurringTransaction::PaymentRecorder.new(occurrence)
                                             .record!(date: @date, source: "auto_matched", amount: @amount).entry
      end
    end

    def correct!(candidate)
      entry = candidate.entry
      return entry if entry.amount == @amount

      allocation = candidate.occurrence.allocations.first
      allocator = RecurringTransaction::Allocator.new(candidate.occurrence)
      allocator.unallocate!(allocation)
      entry.update!(amount: @amount)
      allocator.allocate!(entry: entry, source: allocation.source, paid_on: entry.date)
      entry
    end
end
