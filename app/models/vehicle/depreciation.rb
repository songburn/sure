# What a vehicle loses in value: a percentage a year of what it is still worth, taken off once a
# month, on the day it was bought or last valued by hand. Follows one calculation of balances from
# day to day.
class Vehicle::Depreciation
  def initialize(yearly_rate:, currency:)
    @monthly_factor = ((1 - yearly_rate.to_f / 100)**(1 / 12.0)).to_d(15)
    @precision = Money::Currency.new(currency).default_precision
  end

  # A price or a value set by hand: the months are counted from here.
  def restart(date)
    @since = date
  end

  def value_on(date, value)
    due?(date) ? (value * @monthly_factor).round(@precision) : value
  end

  private
    def due?(date)
      return false unless @since && date > @since

      months = (date.year - @since.year) * 12 + date.month - @since.month
      @since + months.months == date
    end
end
