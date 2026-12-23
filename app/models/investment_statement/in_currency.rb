# The statement read in a currency of the user's choice, for the Portfolio page. What was invested is
# converted at the rate of the day of each purchase, so the gain is what the money made in that
# currency; today's values convert at today's rate, as everywhere.
class InvestmentStatement::InCurrency < InvestmentStatement
  class FamilyView < SimpleDelegator
    attr_reader :currency

    def initialize(family, currency)
      super(family)
      @currency = currency
    end
  end

  def initialize(family, currency:, user: nil)
    super(FamilyView.new(family, currency), user: user)
  end

  def currency = family.currency

  def position_value(holding)
    money(convert_to_family_currency(holding.amount, holding.currency))
  end

  def position_avg_cost(holding)
    money(cost_in_family_currency(holding) / holding.qty) if holding.avg_cost && holding.qty.positive?
  end

  def position_trend(holding)
    Trend.new(current: position_value(holding), previous: money(cost_in_family_currency(holding))) if holding.avg_cost
  end

  # The account's balance in the chosen currency, or in its own while there is no rate.
  def account_balance(account)
    rate_known = account.currency == currency || exchange_rates[account.currency]
    rate_known ? money(convert_to_family_currency(account.balance, account.currency)) : account.balance_money
  end

  # What all the accounts were worth over a period; the whole time starts with the first of them.
  def value_series(period:)
    first_day = Balance.where(account_id: investment_accounts.map(&:id)).minimum(:date) if period.key == "all_time"
    period = Period.new(key: "all_time", start_date: first_day, end_date: period.end_date) if first_day && first_day > period.start_date

    Balance::LinkedInvestmentSeriesNormalizer.aggregate_accounts(
      accounts: investment_accounts, currency: currency, period: period, favorable_direction: "up", interval: period.interval
    )
  end

  private
    def money(amount) = Money.new(amount, currency)

    def cost_in_family_currency(holding)
      purchase_rate = purchase_rates[holding.id]
      return super unless purchase_rate

      holding.qty * holding.avg_cost.amount * purchase_rate
    end

    # The average rate each foreign position was bought at, weighted by what its open lots cost. A
    # position whose lots or their rates are not known has none and converts at today's rate.
    def purchase_rates
      @purchase_rates ||= begin
        foreign = holdings_with_avg_costs.select { |holding| holding.currency != currency && holding.avg_cost }
        Holding.open_lots_for(foreign).filter_map { |id, lots| [ id, purchase_rate_of(lots) ] if lots.present? }.to_h.compact
      end
    end

    def purchase_rate_of(lots)
      return if lots.any? { |lot| lot.acquired_on.nil? || lot.unit_cost.nil? }

      costs = lots.map { |lot| [ lot.qty * lot.unit_cost, rate_on(lot.acquired_on, lot.currency) ] }
      total = costs.sum(&:first)
      return if total.zero? || costs.any? { |_, rate| rate.nil? }

      costs.sum { |cost, rate| cost * rate } / total
    end

    # The rate of that day or the last one before it, from a history read once per currency.
    def rate_on(date, from)
      return 1 if from == currency

      @rate_history ||= {}
      history = @rate_history[from] ||= ExchangeRate.where(from_currency: from, to_currency: currency).where("rate > 0").order(:date).pluck(:date, :rate)
      after = history.bsearch_index { |day, _| day > date } || history.size
      history[after - 1].last if after.positive?
    end
end
