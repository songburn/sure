# What a regular payment is waiting for: the oldest cycle still open, or the one with an operation
# to check, and what is said about it.
class Bills::NextPayment
  attr_reader :series, :occurrence, :suggestion

  # The operations to check that the person may see: the matcher looks through accounts that are not
  # shared with everyone.
  def self.suggestions(user)
    RecurringAllocation.suggested.left_joins(:entry)
                       .merge(Entry.where(id: nil).or(Entry.where(account_id: Account.accessible_by(user).select(:id))))
                       .includes(entry: :account)
  end

  # For many payments in three queries.
  # @return [Hash{String => Bills::NextPayment}] by the id of the series
  def self.for(series, user:)
    open = RecurringOccurrence.open_status.where(recurring_transaction_id: series.map(&:id)).order(:due_on).to_a
    RecurringOccurrence.preload_confirmed_allocated(open)
    # The likeliest operation comes last and stays.
    suggestions = suggestions(user).where(recurring_occurrence_id: open.map(&:id))
                                   .order(match_confidence: :asc, created_at: :desc)
                                   .index_by(&:recurring_occurrence_id)
    open = open.group_by(&:recurring_transaction_id)

    series.to_h do |item|
      own = open.fetch(item.id, []).sort_by(&:effective_due_on)
      own.each { |occurrence| occurrence.recurring_transaction = item }
      occurrence = own.find { |candidate| suggestions.key?(candidate.id) } || own.first
      [ item.id, new(item, occurrence: occurrence, suggestion: suggestions[occurrence&.id]) ]
    end
  end

  def initialize(series, occurrence: nil, suggestion: nil)
    @series = series
    @occurrence = occurrence
    @suggestion = suggestion
  end

  def date
    occurrence&.effective_due_on
  end

  # What is still to be paid.
  def amount
    return series.amount_money.abs unless occurrence

    remaining = occurrence.remaining_amount_money
    remaining.positive? ? remaining : occurrence.resolved_expected_amount_money
  end

  # Whether the daily job will write the operation on its own (RecurringTransaction::AutoRecorder).
  def records_itself?
    occurrence.present? && series.active? && series.auto_record? && suggestion.nil? &&
      date >= series.auto_record_from && !occurrence.overdue? && occurrence.confirmed_allocated.zero?
  end
end
