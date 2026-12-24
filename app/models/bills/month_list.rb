# One month of payments: what is still owed, what is paid and, for the current month, the rare
# payments ahead. Everything goes by the day a payment is shown at, so a snoozed one is listed in
# the month it was moved to, and one paid early in the month it is due.
class Bills::MonthList
  MONTHS_AHEAD = 13
  YEARS_IN_PICKER = 4
  SERIES_PRELOADS = %i[category merchant recurrence_rules].freeze

  attr_reader :month

  # @param month [String, nil] "2026-12"; anything unreadable means the current month
  def initialize(user, month: nil)
    @user = user
    @family = user.family
    @month = requested_month(month)
  end

  def current?
    month == this_month
  end

  # nil at the first month that holds a payment.
  def previous_month
    month << 1 if month > first_month
  end

  def next_month
    month >> 1 if month < last_month
  end

  def reaches?(date)
    date.between?(first_month, last_month)
  end

  # The latest years that have months to open. Older ones are reached with the arrow.
  def years
    years = (first_month.year..last_month.year).to_a.last(YEARS_IN_PICKER)
    ([ month.year ] | years).sort
  end

  # Open payments of the month, late ones first. The current month also carries what is still
  # unpaid from the months before it.
  def owed
    @owed ||= occurrences.select { |occurrence| occurrence.scheduled? && occurrence.recurring_transaction.active? }
                         .sort_by { |occurrence| [ occurrence.overdue? ? 0 : 1, occurrence.effective_due_on ] }
  end

  # Newest payment first.
  def paid
    @paid ||= occurrences.select(&:paid?).sort_by { |occurrence| paid_on(occurrence) }.reverse
  end

  # Cycles closed without a payment. Listed because their row is the only way to reopen one.
  def passed_over
    @passed_over ||= occurrences.select { |occurrence| occurrence.skipped? || occurrence.missed? }
                                .sort_by(&:effective_due_on)
  end

  # The next payment of everything that comes less often than monthly. The arrows would hide a
  # yearly insurance until its own month.
  def rare_ahead
    return [] unless current?

    @rare_ahead ||= begin
      listed = owed.map(&:recurring_transaction_id)
      upcoming = with_series(payable_occurrences.open_status.where("#{RecurringOccurrence::EFFECTIVE_DUE_ON_SQL} > ?", month.end_of_month))
      upcoming.sort_by(&:effective_due_on)
              .uniq(&:recurring_transaction_id)
              .select { |occurrence| occurrence.recurring_transaction.active? && rare?(occurrence.recurring_transaction) }
              .reject { |occurrence| listed.include?(occurrence.recurring_transaction_id) }
    end
  end

  def empty?
    [ owed, paid, passed_over, rare_ahead ].all?(&:empty?)
  end

  def owed_total
    @owed_total ||= total(owed.map(&:remaining_amount_money))
  end

  def paid_total
    @paid_total ||= total(paid.map { |occurrence| paid_amount(occurrence) })
  end

  # What was really paid. A cycle can be marked paid with no operation behind it.
  def paid_amount(occurrence)
    occurrence.confirmed_allocated.positive? ? occurrence.confirmed_allocated_money : occurrence.resolved_expected_amount_money
  end

  def paid_on(occurrence)
    @paid_dates ||= RecurringAllocation.confirmed
                                       .where(recurring_occurrence_id: occurrences.map(&:id))
                                       .group(:recurring_occurrence_id)
                                       .maximum(:paid_on)
    @paid_dates[occurrence.id] || occurrence.effective_due_on
  end

  # The operation that looks like this payment and waits for a yes or a no.
  def suggestion_for(occurrence)
    @suggestions ||= RecurringAllocation.suggested
                                        .where(recurring_occurrence_id: (owed + rare_ahead).map(&:id))
                                        .includes(:entry)
                                        .order(match_confidence: :asc, created_at: :desc)
                                        .index_by(&:recurring_occurrence_id)
    @suggestions[occurrence.id]
  end

  private
    attr_reader :user, :family

    def this_month
      Date.current.beginning_of_month
    end

    def last_month
      this_month >> MONTHS_AHEAD
    end

    def first_month
      @first_month ||= [ payable_occurrences.minimum(Arel.sql(RecurringOccurrence::EFFECTIVE_DUE_ON_SQL))&.beginning_of_month, this_month ].compact.min
    end

    def requested_month(value)
      Date.strptime(value.to_s, "%Y-%m").beginning_of_month.clamp(first_month, last_month)
    rescue ArgumentError
      this_month
    end

    # A paused series stays in: what it was paid before the pause belongs to its month.
    def payable
      family.recurring_transactions
            .where(status: %w[active inactive paused])
            .obligations(%w[CreditCard Loan])
            .accessible_by(user)
    end

    def payable_occurrences
      family.recurring_occurrences.where(recurring_transaction_id: payable.select(:id))
    end

    def occurrences
      @occurrences ||= begin
        generate_ahead
        in_month = payable_occurrences.where("#{RecurringOccurrence::EFFECTIVE_DUE_ON_SQL} BETWEEN ? AND ?", month, month.end_of_month)
        in_month = in_month.or(payable_occurrences.open_status.where("#{RecurringOccurrence::EFFECTIVE_DUE_ON_SQL} < ?", month)) if current?
        with_series(in_month)
      end
    end

    def with_series(scope)
      scope.includes(recurring_transaction: SERIES_PRELOADS).to_a.tap do |list|
        RecurringOccurrence.preload_confirmed_allocated(list)
      end
    end

    # Payments are only generated some 90 days ahead; a later month gets its own when opened.
    def generate_ahead
      through = month.end_of_month
      return if through < Date.current + RecurringTransaction::OccurrenceGenerator::HORIZON_DAYS

      payable.active.find_each do |series|
        RecurringTransaction::OccurrenceGenerator.new(series).generate!(through: through)
      end
    end

    def rare?(series)
      series.one_off? || series.schedule.occurrences_per_year < 12
    end

    def total(amounts)
      Bills::Total.new(amounts, currency: family.currency)
    end
end
