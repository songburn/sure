# The months of the report as pairs of bars, for the bar-chart controller. A long period gets a
# pair a year: months would leave no room for the bars.
class Reports::IncomeExpenseBars
  # `months` are the rows of the table beside the chart (ReportsController#build_trends_data).
  def initialize(months, yearly: false, today: Date.current)
    @months = months
    @yearly = yearly
    @today = today
  end

  def as_json(*)
    groups = @months.group_by { |month| @yearly ? month[:calendar_month].beginning_of_year : month[:calendar_month] }
    groups.map do |start, rows|
      {
        label: @yearly ? start.year.to_s : I18n.l(start, format: :short_month_year),
        short_label: @yearly ? start.year.to_s : I18n.l(start, format: :month_alone),
        income: rows.sum { |row| row[:income] }.to_f.round(2),
        expense: rows.sum { |row| row[:expenses] }.to_f.round(2),
        highlighted: start == groups.keys.last,
        partial: @today < (@yearly ? start.end_of_year : start.end_of_month)
      }
    end
  end
end
