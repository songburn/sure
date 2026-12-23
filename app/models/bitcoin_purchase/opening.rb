# The BTC an account starts with: how much, since when and, if known, what it cost.
class BitcoinPurchase::Opening
  include ActiveModel::Model
  include ActiveModel::Attributes

  TOTAL = "total".freeze
  PER_UNIT = "per_unit".freeze
  PRICE_KINDS = [ TOTAL, PER_UNIT ].freeze

  attribute :qty, :decimal
  attribute :date, :date
  attribute :price, :decimal
  attribute :price_kind, :string, default: TOTAL
  attribute :currency, :string
  attribute :account_currency, :string

  validates :qty, numericality: { greater_than: 0 }
  validates :price, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :date, presence: true, comparison: { less_than_or_equal_to: -> { Date.current } }
  validate :price_converts, if: -> { price && date }

  def given?
    !qty.nil? || !price.nil?
  end

  def cost_known?
    !price.nil?
  end

  # What the units count at when they arrive: their cost, or what they were worth that day.
  def value
    return cost if cost_known?

    BitcoinPurchase.market_value(qty, currency: account_currency, date: date) || 0
  end

  # The money is there the day before, so that the purchase leaves no debt.
  def money_date
    date - 1.day
  end

  # Expects the account to open with #value on #money_date.
  def book!(account)
    BitcoinPurchase.book!(account: account, date: date, qty: qty, value: value, cost_known: cost_known?)
  end

  private
    def cost
      total = price_kind == PER_UNIT ? price * qty : price
      Money.new(total, currency.presence || account_currency).exchange_to(account_currency, date: date).amount.round(4)
    end

    def price_converts
      cost
    rescue Money::ConversionError
      errors.add(:price, :no_rate, message: I18n.t("bitcoin_purchases.errors.no_rate"))
    end
end
