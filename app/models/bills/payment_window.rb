# One regular payment in its window: what it waits for, what was paid, and what can be done now.
class Bills::PaymentWindow
  CHART_POINTS = 12
  UNDO_BESIDE_BUTTON = 1.day

  attr_reader :series, :user

  delegate :occurrence, :suggestion, to: :next_payment

  # @param occurrence_id [String, nil] the cycle to speak of while it is open
  def initialize(series, user:, occurrence_id: nil)
    @series = series
    @user = user
    @occurrence_id = occurrence_id
  end

  def next_payment
    @next_payment ||= named_payment || Bills::NextPayment.for([ series ], user: user).fetch(series.id)
  end

  def income?
    series.typed_income? || (series.amount.negative? && !series.transfer?)
  end

  # What was paid, the newest first.
  def payments
    @payments ||= RecurringAllocation.confirmed
                                     .joins(:recurring_occurrence)
                                     .where(recurring_occurrences: { recurring_transaction_id: series.id })
                                     .includes(entry: :entryable)
                                     .order(paid_on: :desc, created_at: :desc)
                                     .to_a
  end

  # The year of the newest payment, so that January does not begin with a zero.
  def year
    payments.first&.paid_on&.year
  end

  def year_total
    payments.select { |payment| payment.paid_on.year == year }.sum(Money.new(0, series.currency)) { |payment| amount_of(payment) }
  end

  # What the operation says, so that opening it shows the same amount: it may have been corrected
  # since. One that pays several bills counts with its part.
  def amount_of(payment)
    entry = payment.entry
    whole = entry && entry.currency == payment.currency && bills_paid_by[entry.id] == 1

    whole ? entry.amount_money.abs : payment.allocated_amount_money
  end

  # The last payments, oldest first, when they were not all the same. Two make no curve.
  # @return [Array(Date, BigDecimal), nil]
  def curve
    points = payments.first(CHART_POINTS).reverse.map { |payment| [ payment.paid_on, amount_of(payment).amount ] }
    points if points.size > 2 && points.map(&:last).uniq.many?
  end

  # Whether the operation may be opened: the series can be shared while its account is not.
  def opens?(payment)
    return false unless payment.entry

    @open_accounts ||= Account.accessible_by(user).where(id: payments.filter_map { |item| item.entry&.account_id }).ids
    @open_accounts.include?(payment.entry.account_id)
  end

  # Reading a shared payment is fine, changing it is not.
  def writable?
    series.account_id.nil? || Account.writable_by(user).exists?(id: series.account_id)
  end

  # Whether it is for a person to say that it is paid.
  def payable?
    open_to_change? && suggestion.nil? && !next_payment.records_itself? && (undoable.nil? || pressing?)
  end

  # Whether the menu can answer about the cycle: passed over, or paid by an operation already
  # recorded.
  def answerable?
    open_to_change?
  end

  def manual_payment
    @manual_payment ||= RecurringTransaction::ManualPayment.new(occurrence, user: user) if occurrence
  end

  # The cycle a person closed last, until the next one needs attention. When that one does already,
  # as with two late ones, a wrong tap can be taken back for a day.
  def undoable
    return @undoable if defined?(@undoable)

    closed = series.recurring_occurrences.closed.order(closed_at: :desc, due_on: :desc).first
    fits = closed && writable? &&
           (!pressing? || closed.closed_at > UNDO_BESIDE_BUTTON.ago) &&
           RecurringTransaction::ManualPayment.new(closed, user: user).undoable?
    @undoable = fits ? closed : nil
  end

  private
    def bills_paid_by
      @bills_paid_by ||= RecurringAllocation.where(entry_id: payments.filter_map(&:entry_id)).group(:entry_id).count
    end

    def named_payment
      return if @occurrence_id.blank?

      occurrence = series.recurring_occurrences.open_status.find_by(id: @occurrence_id)
      return unless occurrence

      occurrence.recurring_transaction = series
      suggestion = Bills::NextPayment.suggestions(user).where(recurring_occurrence_id: occurrence.id).order(match_confidence: :desc).first
      Bills::NextPayment.new(series, occurrence: occurrence, suggestion: suggestion)
    end

    def open_to_change?
      occurrence.present? && series.active? && writable?
    end

    def pressing?
      occurrence.present? && (occurrence.due? || occurrence.overdue?)
    end
end
