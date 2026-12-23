# Moves an account kept in BTC to the family's currency, with the BTC as a position on it.
# A one-off for accounts made before BTC became a position: delete it, with its controller, views and
# the notice on the account page, once no such account is left.
#
# - A transfer keeps the money the other side paid or got, and a purchase or a sale is added to it.
# - Any other operation counts at the day's rate and gets a purchase or a sale as well.
# - A balance entered by hand becomes units moved in or out, at a cost nothing here knows.
class BitcoinPurchase::AccountConversion
  NoRate = Class.new(StandardError)

  Step = Data.define(:entry, :qty, :transfer) do
    def id = entry.id
    def date = entry.date
    def opening? = entry.valuation? && entry.entryable.opening_anchor?
    def balance_update? = entry.valuation? && !opening?
  end

  attr_reader :account, :opening

  def self.possible?(account)
    account.crypto? && account.manual? &&
      account.currency == BitcoinPurchase::CURRENCY &&
      account.family.currency != BitcoinPurchase::CURRENCY &&
      account.trades.none?
  end

  # `quantities` are exact amounts by entry id, for those the account had rounded.
  def initialize(account, opening: {}, quantities: {})
    @account = account
    @quantities = quantities.to_h
    @opening = BitcoinPurchase::Opening.new({ qty: opening_step&.qty, date: opening_step&.date, currency: target, account_currency: target }.merge(opening.to_h.symbolize_keys))
  end

  def target
    account.family.currency
  end

  def opening_step
    steps.find(&:opening?)
  end

  # What the account went through, oldest first; a balance typed in closes its day.
  def steps
    @steps ||= begin
      held = 0
      entries = account.entries.includes(:entryable).sort_by { |entry| [ entry.date, valuation_rank(entry), entry.created_at ] }
      entries.filter_map do |entry|
        qty = entry.valuation? ? entry.amount - held : -entry.amount
        held += qty
        Step.new(entry: entry, qty: qty, transfer: transfer_of(entry)) unless qty.zero? && !entry.valuation?
      end
    end
  end

  # @return [Boolean] false when the opening price or date is wrong; see #errors
  def convert!
    return false unless opening_valid?

    originals = steps
    Account.transaction do
      account.lock!
      account.update!(currency: target, balance: 0, cash_balance: 0)
      account.accountable.update!(subtype: "exchange")
      account.balances.delete_all
      originals.each { |step| convert(step) }
    end
    account.sync_later
    true
  end

  def errors
    opening.errors
  end

  # Each step made by a transfer with the money it moved, in the account's new currency.
  def transfers
    steps.select(&:transfer).to_h { |step| [ step, Money.new(money(step), target) ] }
  end

  private
    attr_reader :quantities

    def valuation_rank(entry)
      return 1 unless entry.valuation?

      entry.entryable.opening_anchor? ? 0 : 2
    end

    def transfer_of(entry)
      return unless entry.transaction?

      transfer = entry.entryable.transfer_as_inflow || entry.entryable.transfer_as_outflow
      transfer if transfer&.confirmed?
    end

    def opening_valid?
      return true unless opening_step&.qty&.positive?

      opening.valid?
      first = steps.reject(&:opening?).map(&:date).min
      errors.add(:date, :less_than_or_equal_to, count: I18n.l(first)) if first && opening.date && opening.date > first
      errors.none?
    end

    def convert(step)
      if step.opening?
        convert_opening(step)
      elsif step.balance_update?
        convert_balance_update(step)
      else
        convert_operation(step)
      end
    end

    def convert_opening(step)
      return step.entry.update!(amount: 0, currency: target) unless step.qty.positive?

      step.entry.update!(amount: opening.value, currency: target, date: opening.money_date)
      opening.book!(account)
    end

    def convert_operation(step)
      qty = exact(step)
      value = step.transfer ? money(step) : market_value(qty, step.date)

      step.entry.update!(amount: qty.positive? ? -value : value, currency: target)
      step.transfer.update!(amount: value) if step.transfer && qty.negative?
      BitcoinPurchase.book!(account: account, date: step.date, qty: qty, value: value, transfer: step.transfer)
    end

    def convert_balance_update(step)
      step.entry.destroy!
      return if step.qty.zero?

      value = market_value(step.qty, step.date)
      account.entries.create!(
        name: I18n.t("bitcoin_purchases.entry.moved"), date: step.date, amount: step.qty.positive? ? -value : value, currency: target,
        entryable: Transaction.new(kind: "funds_movement")
      )
      BitcoinPurchase.book!(account: account, date: step.date, qty: step.qty, value: value, cost_known: false)
    end

    # The money on the other side of a transfer.
    def money(step)
      other = [ step.transfer.inflow_transaction, step.transfer.outflow_transaction ].find { |leg| leg.id != step.entry.entryable_id }.entry
      other.amount_money.abs.exchange_to(target, date: step.date).amount.round(4)
    rescue Money::ConversionError
      raise NoRate, step.date.iso8601
    end

    def exact(step)
      given = quantities[step.id].presence&.to_d
      return step.qty unless given&.positive?

      step.qty.positive? ? given : -given
    end

    def market_value(qty, date)
      BitcoinPurchase.market_value(qty.abs, currency: target, date: date) || raise(NoRate, date.iso8601)
    end
end
