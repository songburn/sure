# The span of dates the transactions page lists. Its kind is read from the dates alone, so a link
# from another page that asks for a month's dates opens as that month, with arrows to the next one.
class Transaction::ListPeriod
  STEPS = { monthly: 1.month, quarterly: 3.months, yearly: 1.year }.freeze
  YEARS_OFFERED = 9

  attr_reader :start_date, :end_date

  class << self
    def current_month
      starting(:monthly, Date.current)
    end

    def all_time
      new(nil, nil)
    end

    # @param type [Symbol] a key of STEPS
    # @param date [Date] any day of the period
    def starting(type, date)
      case type
      when :monthly then new(date.beginning_of_month, date.end_of_month)
      when :quarterly then new(date.beginning_of_quarter, date.end_of_quarter)
      when :yearly then new(date.beginning_of_year, date.end_of_year)
      else raise ArgumentError, "Unknown period type: #{type}"
      end
    end

    # Dates as they arrive in a URL: an unreadable one is left out, a reversed pair is swapped.
    def parse(start_date, end_date)
      from, to = [ start_date, end_date ].map { |value| to_date(value) }
      from, to = to, from if from && to && from > to
      new(from, to)
    end

    private
      def to_date(value)
        Date.parse(value.to_s)
      rescue Date::Error
        nil
      end
  end

  def initialize(start_date, end_date)
    @start_date = start_date
    @end_date = end_date
  end

  def type
    @type ||= if all_time?
      :all_time
    else
      STEPS.keys.find { |type| covers_whole?(type) } || :custom
    end
  end

  def all_time?
    start_date.nil? && end_date.nil?
  end

  # nil for a period that has no neighbours: all time and dates picked by hand.
  def previous
    self.class.starting(type, start_date - STEPS[type]) if STEPS.key?(type)
  end

  # nil also for the current period: what is ahead has a list of its own.
  def next
    return unless STEPS.key?(type)

    following = start_date + STEPS[type]
    self.class.starting(type, following) if following <= Date.current
  end

  # The day the picker opens at: the month, quarter and year around it are the marked ones.
  def anchor
    start_date || end_date || Date.current
  end

  def ==(other)
    other.is_a?(self.class) && start_date == other.start_date && end_date == other.end_date
  end

  # @return [Hash] the dates as search filters
  def to_filters
    { "start_date" => start_date&.iso8601, "end_date" => end_date&.iso8601 }.compact
  end

  # The years the picker offers around the one shown, never later than the current one.
  def years
    last = [ anchor.year + YEARS_OFFERED / 2, Date.current.year ].min
    ((last - YEARS_OFFERED + 1)..last).to_a
  end

  private
    # A period that ends today is the current one so far, the way reports link to it.
    def covers_whole?(type)
      return false unless start_date && end_date

      whole = self.class.starting(type, start_date)
      start_date == whole.start_date &&
        (end_date == whole.end_date || (end_date == Date.current && end_date < whole.end_date))
    end
end
