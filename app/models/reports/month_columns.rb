# The columns of a report's charts by month: every calendar month the period touches, or every
# year of a long one.
class Reports::MonthColumns
  # Fewer than a quarter's months are no course to look at.
  MINIMUM = 3

  # `start` and `finish` are the column's days inside the period. A `whole` column is a finished
  # month (or year) that the period covers from end to end, one fit for an average.
  Column = Data.define(:start, :finish, :whole, :future, :label, :short_label) do
    def cover?(date)
      date.between?(start.beginning_of_month, finish)
    end
  end

  include Enumerable

  attr_reader :yearly

  def initialize(start_date:, end_date:, yearly: false, today: Date.current)
    @start_date = start_date
    @end_date = end_date
    @yearly = yearly
    @today = today
  end

  def each(&block)
    columns.each(&block)
  end

  def enough?
    yearly || columns.size >= MINIMUM
  end

  private
    def columns
      @columns ||= begin
        step = yearly ? 1.year : 1.month
        first = yearly ? @start_date.beginning_of_year : @start_date.beginning_of_month
        starts = [ first ]
        starts << starts.last + step while starts.last + step <= @end_date
        starts.map { |start| column(start, start + step - 1.day) }
      end
    end

    def column(start, finish)
      Column.new(
        start: [ start, @start_date ].max,
        finish: [ finish, @end_date ].min,
        whole: start >= @start_date && finish <= @end_date && finish < @today,
        future: start > @today,
        label: yearly ? start.year.to_s : I18n.l(start, format: :month_year),
        short_label: yearly ? start.year.to_s : I18n.l(start, format: :month_alone)
      )
    end
end
