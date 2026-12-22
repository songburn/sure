require "test_helper"

class QuickEntry::AmountTextTest < ActiveSupport::TestCase
  {
    "12,50 zł" => [ "12.50", "PLN" ],
    "0,25 zł" => [ "0.25", "PLN" ],
    "1 759,00 zł" => [ "1759.00", "PLN" ],
    "1\u00A0759,00\u00A0zł" => [ "1759.00", "PLN" ],
    "1\u202F234\u202F567,89 zł" => [ "1234567.89", "PLN" ],
    "PLN 12.50" => [ "12.50", "PLN" ],
    "12,50" => [ "12.50", "PLN" ],
    "12" => [ "12", "PLN" ],
    "12,5 zł" => [ "12.5", "PLN" ],
    "12,50 €" => [ "12.50", "EUR" ],
    "€1,234.56" => [ "1234.56", "EUR" ],
    "1.234,56 €" => [ "1234.56", "EUR" ],
    "1,234 €" => [ "1234", "EUR" ],
    "9,99 $" => [ "9.99", "USD" ],
    "US$9.99" => [ "9.99", "USD" ],
    "$9.99 USD" => [ "9.99", "USD" ],
    "£3.20" => [ "3.20", "GBP" ],
    "\u200E£3.20" => [ "3.20", "GBP" ],
    "¥1,234" => [ "1234", "JPY" ],
    "199,00 Kč" => [ "199.00", "CZK" ],
    "4 990 Ft" => [ "4990", "HUF" ],
    "CHF 1’234.50" => [ "1234.50", "CHF" ],
    "KWD 1.234" => [ "1.234", "KWD" ]
  }.each do |text, (amount, currency)|
    test "reads #{text.inspect}" do
      result = QuickEntry::AmountText.parse(text, default_currency: "PLN")

      assert_equal BigDecimal(amount), result.amount
      assert_equal currency, result.currency
    end
  end

  [
    nil, "", "zł", "Kaufland", "-12,50 zł", "−12,50 zł", "12,50 kr", "12,50 quux", "$12.50 CAD",
    "12,50 zł 3", "1,23,45 zł", "0,125 zł", "1234,567 zł", ".50 zł", "12:30"
  ].each do |text|
    test "refuses #{text.inspect}" do
      assert_nil QuickEntry::AmountText.parse(text, default_currency: "PLN")
    end
  end

  test "a shared symbol means the family's own currency when it uses that symbol" do
    assert_equal "CAD", QuickEntry::AmountText.parse("$5.00", default_currency: "CAD").currency
  end

  test "a shared symbol means the currency of the trip the user is on" do
    parse = ->(text, trip) { QuickEntry::AmountText.parse(text, default_currency: "PLN", local_currency: trip) }

    assert_equal "SEK", parse.("120 kr", "SEK").currency
    assert_nil parse.("120 kr", "EUR")
    assert_equal "EUR", parse.("12,50 €", "SEK").currency
    assert_equal "PLN", parse.("12,50 zł", "SEK").currency
  end
end
