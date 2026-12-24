# The period a chart page shows, chosen the way Reports does it: a kind (month, quarter, year...)
# and which one of that kind. ReportsController resolves the same kinds for its own page;
# test/controllers/period_selectable_test.rb holds the two together.
class PeriodSelection
  TYPES = %i[monthly quarterly ytd last_6_months last_12_months all_time custom].freeze
  MONTHS = { monthly: 1, quarterly: 3, ytd: 12, last_6_months: 6, last_12_months: 12 }.freeze
  # Kinds whose periods start on fixed dates, so one can be picked from a grid.
  CALENDAR_TYPES = %i[monthly quarterly ytd].freeze
  DEFAULT_TYPE = :monthly
  PREFERENCE = "period_type".freeze

  # What the older period setting, still used by loan charts, means here.
  FROM_PERIOD_KEY = {
    "last_90_days" => :quarterly,
    "current_year" => :ytd,
    "last_365_days" => :last_12_months,
    "last_5_years" => :all_time,
    "last_10_years" => :all_time,
    "all_time" => :all_time
  }.freeze

  attr_reader :type

  class << self
    # The kind the user picked last; the pages with charts open on it.
    def remembered_type(user)
      type_from(user&.preferences&.dig(PREFERENCE)) || from_period_key(user&.default_period)
    end

    # Dates picked by hand belong to one look at the page and are not kept.
    def remember(user, type)
      return if type == :custom || user.preferences&.dig(PREFERENCE) == type.to_s

      user.with_locked_preferences { |preferences| preferences[PREFERENCE] = type.to_s }
    end

    def type_from(value)
      TYPES.find { |type| type.to_s == value.to_s }
    end

    def from_period_key(key)
      FROM_PERIOD_KEY.fetch(key.to_s, DEFAULT_TYPE)
    end
  end

  # @param type [Symbol] one of TYPES
  # @param start_date [Date, nil] any day of the period; the current one without it
  # @param end_date [Date, nil] read only for :custom
  # @param history_start [Proc, nil] finds the first day there is anything to show, for :all_time
  def initialize(type, start_date: nil, end_date: nil, history_start: nil)
    @type = type
    @given_start = start_date
    @given_end = end_date
    @history_start = history_start
  end

  def start_date
    @start_date ||= case type
    when :custom then custom_dates.first
    when :all_time then all_time_start
    else [ beginning(@given_start || Date.current), latest_start ].min
    end
  end

  # The last day of the period, ahead of today while the period is still going.
  def end_date
    case type
    when :custom then custom_dates.last
    when :all_time then Date.current
    else start_date + MONTHS[type].months - 1.day
    end
  end

  # What to chart: never past today, where there are no balances yet.
  def period
    @period ||= Period.new(key: ("all_time" if type == :all_time), start_date: start_date, end_date: [ end_date, Date.current ].min)
  end

  def steps?
    MONTHS.key?(type)
  end

  def custom?
    type == :custom
  end

  def calendar?
    CALENDAR_TYPES.include?(type)
  end

  def latest?
    !steps? || start_date >= latest_start
  end

  def previous
    at(start_date - MONTHS[type].months) if steps?
  end

  def next
    at(start_date + MONTHS[type].months) unless latest?
  end

  # The same kind of period, around another day.
  def at(date)
    self.class.new(type, start_date: date)
  end

  # Another kind of period: the current one of it, or for :custom the dates shown now, to be adjusted.
  def as(type)
    type == :custom ? self.class.new(type, start_date: period.start_date, end_date: period.end_date) : self.class.new(type)
  end

  def ==(other)
    other.is_a?(self.class) && type == other.type && start_date == other.start_date && end_date == other.end_date
  end

  # The current period goes without dates, so that a kept link stays on the current one.
  def to_params
    return { period_type: type, start_date: start_date.iso8601, end_date: end_date.iso8601 } if custom?

    { period_type: type, start_date: (start_date.iso8601 unless latest?) }.compact
  end

  def label
    case type
    when :monthly then I18n.l(start_date, format: :month_year)
    when :quarterly then I18n.t("reports.index.period_label.quarterly", quarter: start_date.quarter, year: start_date.year)
    when :ytd then I18n.t("reports.index.period_label.#{latest? ? "ytd" : "past_year"}", year: start_date.year)
    else "#{I18n.l(start_date, format: :short_month_year)} – #{I18n.l(end_date, format: :short_month_year)}"
    end
  end

  private
    def beginning(date)
      case type
      when :quarterly then date.beginning_of_quarter
      when :ytd then date.beginning_of_year
      else date.beginning_of_month
      end
    end

    def latest_start
      return beginning(Date.current) if calendar?

      Date.current.beginning_of_month - (MONTHS[type] - 1).months
    end

    def all_time_start
      first_day = @history_start&.call
      first_day && first_day < Date.current ? first_day : Period.from_key("all_time").start_date
    end

    # Reversed dates are swapped, as in Reports. A range that is all ahead has nothing to show.
    def custom_dates
      @custom_dates ||= begin
        dates = [ @given_start || 1.month.ago.to_date, @given_end || Date.current ].sort
        dates.first > Date.current ? [ Date.current, Date.current ] : dates
      end
    end
end
