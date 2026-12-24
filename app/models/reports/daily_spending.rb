# How the spending of a month adds up day by day, beside the average of the months before it.
# Both are net of refunds.
class Reports::DailySpending
  BASELINE_MONTHS = 6

  attr_reader :month

  # history_start: the first operation that counts. A month that began before it is known only in
  # part, so the average leaves it out.
  def initialize(statement, month:, refunds:, history_start:, today: Date.current)
    @statement = statement
    @month = month.beginning_of_month
    @refunds = refunds
    @history_start = history_start
    @today = today
  end

  def any?
    chart[:current].any? && [ *chart[:current], *normal_line ].any? { |point| point[:value].positive? }
  end

  def in_progress?
    today < month.end_of_month
  end

  def total
    money(spent_by(month, last_day))
  end

  # What is usually spent by the same day; by the end of the month, once it is over. Nil without
  # a whole month to compare with.
  def normal
    money(average_by(last_day)) if compared_months.any?
  end

  def change
    total - normal if normal
  end

  # The months in the average, oldest first.
  def compared_months
    @compared_months ||= BASELINE_MONTHS.downto(1).map { |count| month - count.months }
      .select { |start| history_start && start >= history_start }
  end

  # For the spending-chart controller.
  def chart
    @chart ||= {
      days: days,
      current_days: days,
      axis_labels: (1..days).map { |day| I18n.l(month + (day - 1), format: :short) },
      current: points(1..last_day) { |day| spent_by(month, day) },
      comparisons: compared_months.any? ? [ { label: I18n.t("reports.daily_spending.normal"), series: normal_line } ] : []
    }
  end

  private
    attr_reader :statement, :refunds, :history_start, :today

    def days
      month.end_of_month.day
    end

    # The last day there is something to say about; 0 for a month that has not begun.
    def last_day
      return days unless in_progress?

      [ (today - month).to_i + 1, 0 ].max
    end

    def normal_line
      @normal_line ||= compared_months.any? ? points(1..days) { |day| average_by(day) } : []
    end

    def points(range)
      range.map do |day|
        # More money back than spent has no place on an axis that starts at zero.
        { day: day, value: [ yield(day).to_f.round(2), 0 ].max, date_formatted: I18n.l(month + (day - 1), format: :short) }
      end
    end

    def average_by(day)
      compared_months.sum { |start| spent_by(start, day) } / compared_months.size
    end

    # Spent in the month `start` begins, up to and including its `day`. On the last day of the
    # month shown every month is over, so that each counts whole, whatever its length.
    def spent_by(start, day)
      return 0.to_d if day.zero?

      finish = day == days ? start.end_of_month : [ start + (day - 1), start.end_of_month ].min
      running_totals(start)[finish.day - 1]
    end

    def running_totals(start)
      (@running_totals ||= {})[start] ||= begin
        sum = 0.to_d
        start.all_month.map { |date| sum += spent_on(date) }
      end
    end

    def spent_on(date)
      @spending ||= statement.daily_expense_series(period: period).to_h { |row| [ row.date, row.total.to_d ] }
      @returned ||= refunds.by_day(period)
      @spending.fetch(date, 0) - @returned.fetch(date, 0)
    end

    def period
      @period ||= Period.custom(start_date: compared_months.first || month, end_date: month.end_of_month)
    end

    def money(amount)
      Money.new(amount, statement.family.currency)
    end
end
