# The lines under a payment's name on the payments page. Each payment gets one line and its colour:
# what needs the reader most wins.
module BillsListHelper
  # Beyond a month «in 74 days» says less than the date alone.
  COUNTED_DAYS = 31
  TRIAL_NOTICE_DAYS = 14
  PRICE_RISE_DAYS = 30

  def bills_month_path(month)
    bills_path(month: (month.strftime("%Y-%m") unless month == Date.current.beginning_of_month))
  end

  # The year is said only when the date could be taken for one a year away.
  def bills_day(date)
    l(date, format: (date - Date.current).abs < 330 ? :day_month : :long)
  end

  # @return [Array(String, String)] the text and the class of its colour
  def bills_owed_line(occurrence, suggestion: nil)
    date = occurrence.effective_due_on
    days = (date - Date.current).to_i

    if suggestion
      entry = suggestion.entry&.name.presence || t("bills.index.suggestion_unknown_entry")
      [ t("bills.row.looks_like", entry: entry), "text-link" ]
    elsif occurrence.overdue?
      [ t("bills.row.late", count: -days, date: bills_day(date)), "text-destructive" ]
    elsif (trial = bills_trial_line(occurrence.recurring_transaction))
      [ trial, "text-warning" ]
    elsif days.positive? && occurrence.snoozed_until.present? && occurrence.snoozed_until > occurrence.due_on
      [ t("bills.row.snoozed", date: bills_day(date)), "text-secondary" ]
    else
      [ bills_due_line(date, days), "text-secondary" ]
    end
  end

  # @return [Array(String, String), nil] the same for the list of all regular payments
  def bills_regular_line(series, next_date:)
    if (trial = bills_trial_line(series))
      [ trial, "text-warning" ]
    elsif (rise = bills_recent_rise(series))
      [ t("bills.row.price_rise", amount: format_money(rise.previous_amount_money), date: bills_day(rise.effective_on)), "text-warning" ]
    elsif next_date
      [ t(next_date < Date.current ? "bills.row.was_due" : "bills.row.next", date: bills_day(next_date)), "text-secondary" ]
    end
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

  private
    def bills_due_line(date, days)
      case days
      when 0 then t("bills.row.today")
      when 1 then t("bills.row.tomorrow")
      when 2..COUNTED_DAYS then t("bills.row.due_in", count: days, date: bills_day(date))
      else days.negative? ? t("bills.row.was_due", date: bills_day(date)) : bills_day(date)
      end
    end

    def bills_trial_line(series)
      return unless series.active? && series.trial_ends_on&.between?(Date.current, Date.current + TRIAL_NOTICE_DAYS)

      t("bills.row.trial", date: bills_day(series.trial_ends_on))
    end

    def bills_recent_rise(series)
      return unless series.active?

      series.recurring_price_changes
            .select { |change| change.shift.positive? && change.effective_on.between?(Date.current - PRICE_RISE_DAYS, Date.current) }
            .max_by(&:effective_on)
    end
end
