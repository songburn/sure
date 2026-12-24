# A sum in the family's currency. Amounts with no exchange rate are left out and counted, so the
# page can say the figure is short.
class Bills::Total
  attr_reader :money, :unconvertible

  # @param amounts [Array<Money>]
  def initialize(amounts, currency:)
    @unconvertible = 0
    @money = amounts.reduce(Money.new(0, currency)) do |sum, amount|
      sum + amount.exchange_to(currency)
    rescue Money::ConversionError
      @unconvertible += 1
      sum
    end
  end
end
