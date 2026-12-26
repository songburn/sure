# The money a vehicle was bought with: a transfer from the account that paid. Until that day the
# vehicle is worth nothing, so its price does not appear out of nowhere in the net worth. Without
# such a transfer the price is the vehicle's opening balance, as for one owned long before.
class Vehicle::Purchase
  def initialize(vehicle)
    @vehicle = vehicle
  end

  def recorded?
    transfer.present?
  end

  def transfer
    recorded = vehicle.purchase_transfer
    recorded if recorded && recorded.to_account == account
  end

  def paid_from = transfer&.from_account
  def date = transfer&.date
  def price = in_own_currency(inflow)

  # Everything transferred into the vehicle: a price is sometimes paid in parts.
  def paid_in
    account.entries
      .where(entryable_type: "Transaction", entryable_id: Transaction.where(kind: Transaction::TRANSFER_KINDS))
      .where("entries.amount < 0").excluding_pending
      .sum(BigDecimal(0)) { |entry| in_own_currency(entry) }
  end

  # `source` is the account that pays the price the vehicle has now, or the operation that already
  # paid it, whose day and amount then count.
  #
  # @raise [ActiveRecord::RecordInvalid]
  def book!(source)
    old_price, value = opening_price, account.balance
    shown_before = [ old_price, old_price + paid_in ]
    day = source.is_a?(Entry) ? source.date : opening_date
    price = source.is_a?(Entry) ? in_own_currency(source) : old_price
    fail!(:initial_balance, :needed_for_purchase) unless price.positive?

    Transfer.transaction do
      start_empty_before!(day)
      recorded = source.is_a?(Entry) ? transfer_of(source, price) : pay(source, price, day)
      vehicle.update_columns(purchase_transfer_id: recorded.id)
      keep_value!(value, since: day) unless value.in?([ *shown_before, price ])
    end
    account.sync_later
  rescue Money::ConversionError
    fail!(:base, :purchase_without_rate)
  end

  # @raise [ActiveRecord::RecordInvalid]
  def change!(price: nil, date: nil, paid_from: nil)
    fail!(:base, :purchase_locked) if Transfer::Editor.locked?(transfer)

    value, old_price = account.balance, self.price
    paid_from ||= self.paid_from
    price ||= old_price
    fail!(:initial_balance, :needed_for_purchase) unless price.positive?

    Transfer.transaction do
      sent = amount_to_send(price, paid_from, date || self.date)
      Transfer::Editor.new(transfer, from_account: paid_from, date: date, amount: sent, exchange_rate: price / sent).save!
      keep_value!(value, since: self.date) unless value.in?([ old_price, price ])
    end
    account.sync_later
  rescue Money::ConversionError
    fail!(:base, :purchase_without_rate)
  end

  # The transfer is being changed somewhere else: the vehicle has to be empty before its new day,
  # and has no purchase left once the money goes to another account.
  def follow!(to:, date:)
    return forget! if to != account

    start_empty_before!(date) if date
  end

  # Without its transfer the vehicle keeps its price, as one whose payment was never recorded.
  def forget!
    kept_price, day = price, date
    vehicle.update_columns(purchase_transfer_id: nil)
    result = account.set_opening_anchor_balance(balance: kept_price, date: day - 1.day)
    account.set_opening_anchor_balance(balance: kept_price) unless result.success?
  end

  private
    attr_reader :vehicle
    delegate :account, to: :vehicle

    def inflow = transfer.inflow_transaction.entry

    def opening_price
      account.has_opening_anchor? ? account.opening_anchor_balance : vehicle.purchase_price.amount
    end

    def opening_date
      account.opening_anchor_date
    end

    def in_own_currency(entry)
      entry.amount_money.abs.exchange_to(account.currency, date: entry.date).amount.round(4)
    end

    # A balance of nothing the day before, or before an advance paid earlier, unless it already starts
    # earlier.
    def start_empty_before!(day)
      day = [ day, account.entries.where(entryable_type: "Transaction").minimum(:date) ].compact.min
      anchor_moves = !account.has_opening_anchor? || account.opening_anchor_date >= day
      result = account.set_opening_anchor_balance(balance: 0, date: (day - 1.day if anchor_moves))
      fail!(:purchase_date, :must_precede_entries) unless result.success?
    end

    def pay(source, price, day)
      sent = amount_to_send(price, source, day)
      Transfer::Creator.new(
        family: account.family,
        source_account_id: source.id,
        destination_account_id: account.id,
        date: day,
        amount: sent,
        exchange_rate: (price / sent if source.currency != account.currency)
      ).create
    end

    # An expense becomes one half of the transfer. What the user had left out of the statistics to
    # hide the purchase counts again: as a transfer it is not spending anyway.
    def transfer_of(entry, price)
      existing = entry.transaction.transfer_as_outflow
      return existing if existing

      transfer = Transfer.new(
        outflow_transaction: entry.transaction,
        inflow_transaction: Transaction.new(
          entry: account.entries.build(
            amount: -price, currency: account.currency, date: entry.date,
            name: "Transfer from #{entry.account.name}", user_modified: true
          )
        ),
        status: "confirmed"
      )
      transfer.save!
      transfer.confirm!
      entry.update!(excluded: false, user_modified: true)
      transfer.sync_account_later
      transfer
    end

    # What leaves the paying account for the vehicle to cost `price`, at the rate the transfer has
    # already or else that of the day.
    def amount_to_send(price, from, day)
      return price if from.currency == account.currency

      rate = Transfer::Editor.rate(transfer) if recorded? && from.currency == paid_from.currency
      sent = rate ? Money.new(price / rate, from.currency) : Money.new(price, account.currency).exchange_to(from.currency, date: day)
      sent.amount.round(sent.currency.default_precision)
    end

    # The value the user knows the vehicle by stays, unless it was only the price or is worked out
    # by the depreciation.
    def keep_value!(value, since:)
      return if since > Date.current || (vehicle.depreciation && since < Date.current)
      return if account.entries.valuations.where(date: since..Date.current).exists?

      result = Account::ReconciliationManager.new(account).reconcile_balance(balance: value, date: Date.current)
      fail!(:base, result.error_message) unless result.success?
    end

    def fail!(attribute, message)
      vehicle.errors.add(attribute, message)
      raise ActiveRecord::RecordInvalid.new(vehicle)
    end
end
