# What the form of a vehicle offers as having paid for it: the user's accounts and operations
# already recorded. An option is «account:<id>» or «entry:<id>».
class Vehicle::PurchaseSources
  ACCOUNT_TYPES = %w[Depository CreditCard Investment].freeze
  ENTRY_LIMIT = 20
  # Without a price to look for, only the few that could be a vehicle.
  LARGEST_LIMIT = 5
  # How far an operation's amount may be from the price to be offered.
  PRICE_RANGE = 0.5..1.5

  def self.key(source)
    "#{source.model_name.element}:#{source.id}" if source
  end

  # `vehicle` may be new, and then has no price to look for: the largest expenses are offered.
  def initialize(user, vehicle)
    @user = user
    @vehicle = vehicle
  end

  def find(key)
    type, id = key.to_s.split(":", 2)

    case type
    when "account" then accounts.find(id)
    when "entry" then entries.find(id)
    end
  end

  def accounts
    writable_accounts.active.where(accountable_type: ACCOUNT_TYPES).alphabetically
  end

  # The nearest to the price first. A purchase already recorded can only move to another account.
  def suggested_entries
    return [] if vehicle.purchase.recorded?

    scope = entries.includes(:account).limit(ENTRY_LIMIT)
    return scope.where(date: 1.year.ago.to_date..).order(in_vehicle_currency.desc.nulls_last).limit(LARGEST_LIMIT).to_a unless price&.positive?

    distance = Arel::Nodes::NamedFunction.new("ABS", [ in_vehicle_currency - Arel::Nodes.build_quoted(price) ])
    scope.where(in_vehicle_currency.between((price * PRICE_RANGE.begin)..(price * PRICE_RANGE.end)))
         .order(distance.asc, date: :desc).to_a
  end

  private
    attr_reader :user, :vehicle

    def in_vehicle_currency
      rate = ExchangeRate.rate_sql(from: "entries.currency", to: ":currency", on: "entries.date")
      Arel::Nodes::Grouping.new(Arel.sql(Entry.sanitize_sql_array([ "entries.amount * #{rate}", { currency: currency } ])))
    end

    # Ordinary expenses, and transfers into this very vehicle.
    def entries
      expenses = Transaction.where.not(kind: Transaction::TRANSFER_KINDS)
      paid = expenses.or(Transaction.where(id: transfers_into_vehicle))

      Entry.where(account_id: writable_accounts.select(:id), entryable_type: "Transaction", entryable_id: paid.select(:id))
           .where("entries.amount > 0").where(parent_entry_id: nil)
           .excluding_pending.excluding_scheduled.excluding_split_parents
    end

    def transfers_into_vehicle
      return Transfer.none.select(:outflow_transaction_id) unless vehicle.account&.persisted?

      Transfer.confirmed
        .where(inflow_transaction_id: vehicle.account.entries.where(entryable_type: "Transaction").select(:entryable_id))
        .select(:outflow_transaction_id)
    end

    def writable_accounts
      user.family.accounts.where(id: Account.writable_by(user).select(:id)).where.not(id: vehicle.account&.id)
    end

    def currency
      vehicle.account&.currency || user.family.currency
    end

    def price
      vehicle.purchase_price.amount if vehicle.account&.persisted?
    end
end
