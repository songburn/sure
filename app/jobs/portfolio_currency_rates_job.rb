# Brings the history of rates for a portfolio currency right after it is picked; from then on the
# daily import of market data keeps it up.
class PortfolioCurrencyRatesJob < ApplicationJob
  queue_as :medium_priority

  def perform(family)
    PortfolioCurrency.rate_pairs(users: family.users).each do |(from, to), start_date|
      ExchangeRate.import_provider_rates(from: from, to: to, start_date: start_date, end_date: Date.current)
    end
  end
end
