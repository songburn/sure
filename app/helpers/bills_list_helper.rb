# What the payments page and its window say about a payment.
module BillsListHelper
  # Beyond a month «in 74 days» says less than the date alone.
  COUNTED_DAYS = 31
  TRIAL_NOTICE_DAYS = 14
  PRICE_RISE_DAYS = 30

  # The year is said only when the date could be taken for one a year away.
  def bills_day(date)
    l(date, format: (date - Date.current).abs < 330 ? :day_month : :long)
  end

  # The line under a payment's name: what needs the reader most wins, and names its colour.
  # @return [Array(String, String), nil] the text and the class of its colour
  def bills_row_line(payment)
    if payment.suggestion
      entry = payment.suggestion.entry&.name.presence || t("bills.index.suggestion_unknown_entry")
      [ t("bills.row.looks_like", entry: entry), "text-link" ]
    elsif payment.occurrence&.overdue?
      bills_due_line(payment)
    elsif (trial = bills_trial_line(payment.series))
      [ trial, "text-warning" ]
    else
      bills_due_line(payment)
    end
  end

  # @return [Array(String, String), nil] when the payment is due
  def bills_due_line(payment)
    return unless (date = payment.date)

    days = (date - Date.current).to_i
    # With an operation that may be the payment nobody is late yet.
    if payment.occurrence.overdue? && payment.suggestion.nil?
      return [ t("bills.row.late", count: -days, date: bills_day(date)), "text-destructive" ]
    end

    text =
      case days
      when 0 then t("bills.row.today", date: bills_day(date))
      when 1 then t("bills.row.tomorrow", date: bills_day(date))
      when 2..COUNTED_DAYS then t("bills.row.due_in", count: days, date: bills_day(date))
      else days.negative? ? t("bills.row.was_due", date: bills_day(date)) : bills_day(date)
      end
    [ text, "text-secondary" ]
  end

  # A recent rise in price, which joins the date alone: together with «in 27 days» it would not fit
  # a phone. Whatever is more urgent leaves it out.
  # @return [String, nil]
  def bills_risen_from(payment)
    return if payment.suggestion || payment.occurrence.nil? || payment.occurrence.overdue? || bills_trial_line(payment.series)

    rise = bills_recent_rise(payment.series)
    t("bills.row.risen_from", amount: format_money(rise.previous_amount_money)) if rise
  end

  # The amount, with a sign when it is only expected to be so.
  def bills_amount(payment)
    estimated = payment.occurrence ? occurrence_amount_estimated?(payment.occurrence) : payment.series.has_amount_variance?
    "#{"~" if estimated}#{format_money(payment.amount)}"
  end

  # Under the date in the window: how the payment comes, how often and from which account.
  def bills_schedule_line(payment)
    series = payment.series
    rhythm = bills_rhythm(series)&.upcase_first
    rhythm ||= t("bills.rhythm.every_month") unless payment.records_itself?
    parts = [ rhythm, bills_installment_progress(series), series.account&.name ]
    parts.unshift(t("recurring_transactions.status.#{series.status}")) unless series.active?
    parts.unshift(t("bills.window.records_itself")) if payment.records_itself?
    parts.compact.join(" · ")
  end

  # How often a payment comes, nil for a monthly one: that is what the list takes for granted.
  def bills_rhythm(series)
    detected = RecurringTransaction::FrequencyPreset.detect(series).key
    return if detected == "monthly"
    return t("bills.rhythm.#{detected}") if detected.in?([ RecurringTransaction::FrequencyPreset::ONCE, "semimonthly" ])

    rule = series.recurrence_rules.first
    return frequency_label(series) if rule.nil? || series.recurrence_rules.many?
    return t("bills.rhythm.#{rule.frequency}_single") if rule.interval == 1 && rule.frequency != "monthly"

    t("bills.rhythm.#{rule.frequency}", count: rule.interval)
  end

  def bills_series_category(series)
    return transfer_category if series.transfer? && series.category.nil?

    series.category || Category.uncategorized
  end

  # The cycle a payment is for: a month, or a day where several fall into one.
  def bills_cycle(occurrence)
    bills_by_month?(occurrence) ? l(occurrence.due_on, format: :full_month_alone) : bills_day(occurrence.due_on)
  end

  # What was said about a cycle and can be taken back.
  def bills_outcome(occurrence, income: false)
    return t("bills.window.skipped", date: bills_day(occurrence.effective_due_on)) if occurrence.skipped?

    kind = income ? "received" : "paid"
    return t("bills.window.#{kind}_day", date: bills_cycle(occurrence)) unless bills_by_month?(occurrence)

    t("bills.window.#{kind}_month", month: bills_cycle(occurrence).upcase_first)
  end

  # Where a tap on a payment leads: to the operation's own window.
  def bills_operation_path(entry)
    transfer = entry.entryable.try(:transfer)
    transfer ? transfer_path(transfer) : entry_path(entry)
  end

  # Whether a person may part an operation from the payment it is linked to.
  def bills_detachable?(allocation)
    series = allocation.recurring_occurrence.recurring_transaction
    RecurringTransaction::ManualPayment.detachable?(allocation) && Bills::PaymentWindow.new(series, user: Current.user).writable?
  end

  # Labels under the curve: years where the payments are that far apart.
  def bills_curve_format(curve)
    (curve.last.first - curve.first.first).to_i > 400 ? "%Y" : :month_alone
  end

  private
    def bills_by_month?(occurrence)
      occurrence.recurring_transaction.schedule.occurrences_per_year <= 12
    end

    def bills_trial_line(series)
      return unless series.active? && series.trial_ends_on&.between?(Date.current, Date.current + TRIAL_NOTICE_DAYS)

      t("bills.row.trial", date: bills_day(series.trial_ends_on))
    end

    def bills_recent_rise(series)
      series.recurring_price_changes
            .select { |change| change.shift.positive? && change.effective_on.between?(Date.current - PRICE_RISE_DAYS, Date.current) }
            .max_by(&:effective_on)
    end
end
