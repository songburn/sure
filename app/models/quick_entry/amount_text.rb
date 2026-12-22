# Reads an amount the way a phone displays it: "1 759,00 zł", "$1,234.56", "9,99 USD".
# Anything it cannot read for certain is refused (nil), because the callers run
# unattended and a wrong amount would go unnoticed.
class QuickEntry::AmountText
  Result = Data.define(:amount, :currency)

  # Symbols shared by several currencies (and the prefixed forms phones use to tell
  # them apart). A shared symbol missing here, such as "kr", is refused.
  SYMBOLS = {
    "$" => "USD", "US$" => "USD", "CA$" => "CAD", "A$" => "AUD", "NZ$" => "NZD", "HK$" => "HKD",
    "£" => "GBP", "¥" => "JPY", "JP¥" => "JPY", "CN¥" => "CNY"
  }.freeze

  # Spaces of any width, invisible direction marks, and the Swiss thousands apostrophe.
  IGNORED = /[\p{Space}\p{Cf}'’]/
  PATTERN = /\A(?<prefix>[^\d\-−]*)(?<number>\d(?:[\d.,]*\d)?)(?<suffix>[^\d\-−]*)\z/
  GROUPED = /\A[1-9]\d{0,2}([.,])\d{3}(?:\1\d{3})*\z/

  def self.parse(text, default_currency:)
    new(text, default_currency:).parse
  end

  def initialize(text, default_currency:)
    @text = text.to_s.gsub(IGNORED, "")
    @default_currency = Money::Currency.new(default_currency)
  end

  def parse
    return unless (match = PATTERN.match(@text))
    return unless (currency = currency_from(match[:prefix], match[:suffix]))
    return unless (amount = decimal(match[:number], currency))

    Result.new(amount:, currency: currency.iso_code)
  end

  private
    def currency_from(*units)
      units = units.reject(&:empty?)
      return @default_currency if units.empty?

      currencies = units.map { |unit| lookup(unit) }.uniq
      currencies.first if currencies.one?
    end

    def lookup(unit)
      return @default_currency if unit == @default_currency.symbol

      code = SYMBOLS[unit] || iso_code(unit) || code_for_unique_symbol(unit)
      Money::Currency.new(code) if code
    end

    def iso_code(unit)
      unit if Money::Currency.all.key?(unit.downcase) && unit == unit.upcase
    end

    def code_for_unique_symbol(unit)
      matches = Money::Currency.all.values.select { |currency| currency["symbol"] == unit }
      matches.first["iso_code"] if matches.one?
    end

    # The last separator starts the cents unless exactly three digits follow it ("1,234"
    # is a grouped thousand), or the currency itself has three decimals.
    def decimal(number, currency)
      whole, separator, fraction = number.rpartition(/[.,]/)
      max_decimals = [ currency.default_precision, 2 ].max

      if separator.empty? || whole.include?(separator) || fraction.length > max_decimals
        whole, fraction = number, "0"
      end
      return unless whole.match?(/\A\d+\z/) || whole.match?(GROUPED)

      BigDecimal("#{whole.delete(".,")}.#{fraction}")
    end
end
