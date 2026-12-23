# Remembers the currency picked in portfolios/_currency_menu, the way Periodable does the period.
module PortfolioCurrencySelectable
  extend ActiveSupport::Concern

  included do
    before_action :remember_portfolio_currency, only: :show
  end

  private
    def remember_portfolio_currency
      PortfolioCurrency.choose(Current.user, params[:portfolio_currency]) if params[:portfolio_currency].present?
    end
end
