# See BitcoinPurchase::AccountConversion: a one-off, to be removed with it.
class BitcoinConversionsController < ApplicationController
  before_action :set_account

  rescue_from BitcoinPurchase::AccountConversion::NoRate do |error|
    redirect_to account_path(@account), alert: t("bitcoin_purchases.conversion.no_rate", date: l(error.message.to_date))
  end

  def new
    @conversion = BitcoinPurchase::AccountConversion.new(@account)
    @transfers = @conversion.transfers
  end

  def create
    @conversion = BitcoinPurchase::AccountConversion.new(@account, opening: opening_params, quantities: quantities)

    if @conversion.convert!
      redirect_to account_path(@account, tab: "holdings"), notice: t("bitcoin_purchases.conversion.done", currency: @account.currency)
    else
      @transfers = @conversion.transfers
      render :new, status: :unprocessable_entity
    end
  end

  private
    def set_account
      @account = Current.user.accessible_accounts.find(params[:account_id])
      return unless require_account_permission!(@account)

      redirect_to account_path(@account), alert: t("bitcoin_purchases.conversion.not_possible") unless BitcoinPurchase::AccountConversion.possible?(@account)
    end

    def opening_params
      params.fetch(:conversion, {}).fetch(:opening, {}).permit(:qty, :date, :price, :price_kind, :currency)
    end

    def quantities
      params.fetch(:conversion, {}).fetch(:quantities, {}).permit(*@account.entries.pluck(:id)).to_h
    end
end
