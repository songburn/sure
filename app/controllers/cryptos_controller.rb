class CryptosController < ApplicationController
  include AccountableResource

  permitted_accountable_attributes :id, :subtype, :tax_treatment

  def new
    super
    @account.accountable.subtype = "exchange"
  end

  # An account opened with BTC holds it as a position, bought with the money the account starts with.
  def create
    @opening_bitcoin = BitcoinPurchase::Opening.new(opening_bitcoin_params.merge(account_currency: Current.family.currency))
    return super unless @opening_bitcoin.given?
    return render_invalid_opening unless @opening_bitcoin.valid?

    Account.transaction do
      super
      raise ActiveRecord::Rollback unless response.redirect?

      @opening_bitcoin.book!(@account)
    end
    @account.sync_later if response.redirect?
  end

  private
    def opening_bitcoin_params
      params.require(:account).fetch(:opening_bitcoin, {}).permit(:qty, :date, :price, :price_kind, :currency)
    end

    def account_params
      return super unless @opening_bitcoin

      attributes = super.merge(currency: Current.family.currency)
      return attributes unless @opening_bitcoin.given? && @opening_bitcoin.valid?

      attributes.merge(
        balance: @opening_bitcoin.value,
        opening_balance_date: @opening_bitcoin.money_date.iso8601
      ).tap { |attributes| (attributes[:accountable_attributes] ||= {})[:subtype] = "exchange" }
    end

    def render_invalid_opening
      @account = rebuilt_account_from_submission
      @error_message = @opening_bitcoin.errors.full_messages.to_sentence
      set_link_options
      render :new, status: :unprocessable_entity
    end
end
