# Changes what a recorded transfer is made of: its accounts, day, amount and exchange rate. Both
# halves, the fees and the BTC bought with the money are kept together.
class Transfer::Editor
  # The name an operation gets with its transfer, see Transfer::Creator.
  GENERATED_NAME = /\A(?<fee>Transfer fee — )?(?:Transfer|Payment) (?<side>to|from) /

  # Whether these are not the user's to change: they came from a bank, belong to a split, are in a
  # currency other than the account's, or are only a suggested match so far.
  def self.locked?(transfer)
    !transfer.confirmed? || [ transfer.outflow_transaction, transfer.inflow_transaction ].map(&:entry).any? do |entry|
      entry.linked? || entry.split_child? || entry.split_parent? || entry.currency != entry.account.currency
    end
  end

  # What arrived for one unit of what was sent.
  def self.rate(transfer)
    sent, received = [ transfer.outflow_transaction, transfer.inflow_transaction ].map { |transaction| transaction.entry.amount.abs }
    received / sent unless sent.zero?
  end

  # Without a rate the transfer keeps the one it has, or takes the market's when its currencies change.
  def initialize(transfer, from_account: nil, to_account: nil, date: nil, amount: nil, exchange_rate: nil)
    @transfer = transfer
    @new_from = from_account
    @new_to = to_account
    @new_date = date
    @new_amount = amount
    @exchange_rate = exchange_rate
  end

  # Call it with the transfer's row locked. A locked transfer stays as it is.
  #
  # @raise [ActiveRecord::RecordInvalid, Money::ConversionError]
  def save!
    [ outflow, inflow ].each(&:lock!)
    return if self.class.locked?(transfer)

    @from, @to = outflow.account, inflow.account
    @new_from ||= @from
    @new_to ||= @to
    # Told apart by their accounts, so before those change.
    fees = transfer.fee_transactions.includes(entry: :account).map(&:entry)
    source_fees, other_fees = fees.partition { |fee| fee.account_id == @from.id }
    destination_fees = other_fees.select { |fee| fee.account_id == @to.id }
    received = received_amount

    Transfer.transaction do
      transfer.purchased_vehicle&.purchase&.follow!(to: new_to, date: (new_date if date_changed?))
      change(outflow, account: new_from, amount: sent_amount)
      change(inflow, account: new_to, amount: -received)
      source_fees.each { |fee| change(fee, account: new_from) }
      destination_fees.each { |fee| change(fee, account: new_to) }
      changed = [ outflow, inflow, *fees ].select(&:changed?)
      next if changed.empty?

      transfer.amount = sent_amount
      transfer.validate!
      changed.each { |entry| entry.update!(user_modified: true) }
      transfer.save!
      move_bitcoin_purchase!
      reset_kind! if kind(from: @from, to: @to) != kind(from: new_from, to: new_to)
      GoalPledge::Reconciler.run_after_commit(inflow) if accounts_changed?
      ActiveRecord.after_all_transactions_commit { sync(changed) }
    end
  end

  private
    attr_reader :transfer, :new_from, :new_to, :new_date, :new_amount, :exchange_rate

    def outflow = transfer.outflow_transaction.entry
    def inflow = transfer.inflow_transaction.entry
    def sent_amount = new_amount || outflow.amount

    def accounts_changed? = [ @from, @to ] != [ new_from, new_to ]

    # The halves of a matched transfer may have days of their own: they stay until another is chosen.
    def date_changed?
      return @date_changed if defined?(@date_changed)

      @date_changed = new_date.present? && new_date != outflow.date
    end

    def received_amount
      return sent_amount if new_from.currency == new_to.currency

      same_currencies = [ @from, @to ].map(&:currency) == [ new_from, new_to ].map(&:currency)
      rate = exchange_rate || (self.class.rate(transfer) if same_currencies)
      Money.new(sent_amount, new_from.currency)
           .exchange_to(new_to.currency, date: new_date || outflow.date, custom_rate: rate)
           .amount.round(4)
    end

    def change(entry, account:, **attributes)
      entry.assign_attributes(attributes)
      entry.date = new_date if date_changed?
      # Ticked off against a statement of the account it leaves.
      if account != entry.account
        entry.assign_attributes(account: account, currency: account.currency, reconciled_status: "unreconciled", reconciled_at: nil, reconciled_by_statement: nil)
      end
      rename(entry) if accounts_changed?
    end

    # Not a name from the bank or one the user gave.
    def rename(entry)
      match = GENERATED_NAME.match(entry.name)
      return if match.nil? || entry.locked?(:name)

      kind = new_to.liability? ? "Payment" : "Transfer"
      account = match[:side] == "to" ? new_to : new_from
      entry.name = "#{match[:fee]}#{kind} #{match[:side]} #{account.name}"
    end

    def move_bitcoin_purchase!
      BitcoinPurchase.entries_of(transfer).each do |purchase|
        if new_to != @to && !BitcoinPurchase.bookable_in?(new_to)
          transfer.errors.add(:base, I18n.t("transfers.update.bitcoin_purchase"))
          raise ActiveRecord::RecordInvalid, transfer
        end

        purchase.date = new_date if date_changed?
        purchase.trade.update!(currency: new_to.currency)
        purchase.update!(account: new_to, currency: new_to.currency)
        purchase.sync_account_later
      end
    end

    def kind(from:, to:) = Transfer.kind_for_account(to, from_account: from)

    # What the user chose for a transfer into the other account (Transfer#update_investment_contribution!)
    # says nothing about this one.
    def reset_kind!
      outflow = transfer.outflow_transaction
      outflow.unlock_attr!(:kind) if outflow.locked?(:kind)
      transfer.confirm!
    end

    # An account the money no longer touches is counted anew as a whole.
    def sync(entries)
      entries.each(&:sync_account_later)
      ([ @from, @to ] - [ new_from, new_to ]).each(&:sync_later)
    end
end
