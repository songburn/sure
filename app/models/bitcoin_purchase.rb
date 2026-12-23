# Bitcoin bought or sold in an exchange account, booked as a trade: that is what the portfolio, the
# account's chart and the reports value a position by. An account kept in BTC has no position and
# rounds its amounts to four places, so BTC is never an account's currency here.
class BitcoinPurchase
  CURRENCY = "BTC".freeze
  TICKER = "BTCUSD".freeze
  NAME = "Bitcoin".freeze
  PRICE_PROVIDER = "binance_public".freeze
  TRANSFER_KEY = "transfer_id".freeze

  class << self
    def security
      security = Security::Resolver.new(TICKER, exchange_operating_mic: Provider::BinancePublic::BINANCE_MIC, price_provider: PRICE_PROVIDER).resolve
      security.update!(name: NAME) if security.name.blank? || security.name == CURRENCY
      security
    end

    def bookable_in?(account)
      account.crypto? && account.manual? && account.supports_trades?
    end

    # What `qty` of BTC was worth that day, or nil without a rate.
    def market_value(qty, currency:, date:)
      rate = ExchangeRate.find_or_fetch_rate(from: CURRENCY, to: currency, date: date)&.rate
      (qty * rate.to_d).round(4) if rate
    end

    # Books units that came (a positive `qty`) or went. `value` is what was paid or received for them,
    # in the account's currency. With `cost_known: false` it only keeps the account's cash level: the
    # units count as moved in, and what they cost can be set on their lot later.
    def book!(account:, date:, qty:, value:, cost_known: true, transfer: nil)
      label = cost_known ? Trade::CreateForm::SECURITY_TRADE_LABELS.fetch(qty.positive? ? "buy" : "sell") : Trade::TRANSFER_LABEL

      entry = account.entries.create!(
        name: I18n.t("bitcoin_purchases.entry.#{qty.positive? ? "bought" : "sold"}"),
        date: date,
        amount: qty.positive? ? value.abs : -value.abs,
        currency: account.currency,
        entryable: Trade.new(
          security: security,
          qty: qty,
          price: (value.abs / qty.abs).round(10),
          currency: account.currency,
          investment_activity_label: label,
          extra: transfer ? { TRANSFER_KEY => transfer.id } : {}
        )
      )
      entry.lock_saved_attributes!
      entry
    end

    # Creates a transfer (the block's result) and the purchase made with its money, in one go. A
    # repeated submission gets the first transfer back, whose purchase is there already.
    def with_transfer(qty)
      qty = qty.to_d
      return yield unless qty.positive?

      transfer = Transfer.transaction do
        yield.tap do |created|
          next unless created.persisted? && bookable_in?(created.to_account) && entries_of(created).none?

          book!(account: created.to_account, date: created.date, qty: qty, value: money_received(created), transfer: created)
        end
      end
      transfer.to_account.sync_later if transfer.persisted?
      transfer
    end

    # The purchase costs what the transfer brought, also after the transfer's amount was corrected.
    def follow!(transfer)
      entries_of(transfer).each do |entry|
        value = money_received(transfer)
        next if entry.amount.abs == value

        entry.update!(amount: entry.trade.qty.positive? ? value : -value)
        entry.trade.update!(price: (value / entry.trade.qty.abs).round(10))
        entry.account.sync_later
      end
    end

    def entries_of(transfer)
      Entry.where(entryable_type: "Trade", entryable_id: Trade.where("trades.extra ->> ? = ?", TRANSFER_KEY, transfer.id).select(:id))
    end

    private
      def money_received(transfer)
        transfer.inflow_transaction.entry.amount.abs - transfer.derived_destination_fee_amount
      end
  end
end
