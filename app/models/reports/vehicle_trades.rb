# Money that went into vehicles and came back from them: transfers between them and the accounts one
# pays from. A vehicle keeps its value, so its price is no spending, but it is gone from the accounts.
class Reports::VehicleTrades
  PAYING_TYPES = %w[Depository CreditCard Investment Crypto].freeze

  Total = Data.define(:income_money, :expense_money, :count) do
    # What it takes from savings; negative when more came in than went out.
    def net_expense_money = expense_money - income_money
    def any? = count.positive?
  end

  def initialize(family, user:, tag_ids: nil)
    @family = family
    @user = user
    @tag_ids = tag_ids
  end

  def total(period)
    total_of(rows(period))
  end

  # { Date (first of month) => Total }, only for months with any.
  def by_month(period)
    rows(period).group_by(&:first).transform_values { |months| total_of(months) }
  end

  private
    attr_reader :family, :user, :tag_ids

    # [ month, in the family's currency what went out, what came in, how many ]. An amount without an
    # exchange rate is left out, as in the other figures of the report.
    def rows(period)
      @rows ||= {}
      @rows[[ period.start_date, period.end_date ]] ||= begin
        rate = ExchangeRate.rate_sql(from: "entries.currency", to: ":currency", on: "entries.date")
        columns = Entry.sanitize_sql_array([ <<~SQL.squish, currency: family.currency ])
          date_trunc('month', entries.date)::date,
          COALESCE(SUM(entries.amount * #{rate}) FILTER (WHERE entries.amount > 0), 0),
          COALESCE(SUM(-entries.amount * #{rate}) FILTER (WHERE entries.amount < 0), 0),
          COUNT(*)
        SQL

        entries.where(date: period.date_range).group("date_trunc('month', entries.date)::date").pluck(Arel.sql(columns))
      end
    end

    # The halves in the paying accounts.
    def entries
      accounts = user.finance_accounts.visible.included_in_reports.where(accountable_type: PAYING_TYPES)
      transactions = family.transactions.where(id: other_halves(:outflow_transaction_id, :inflow_transaction_id))
        .or(family.transactions.where(id: other_halves(:inflow_transaction_id, :outflow_transaction_id)))
      transactions = transactions.with_any_tag(tag_ids) if tag_ids.present?

      Entry.where(account_id: accounts.select(:id), entryable_type: "Transaction", entryable_id: transactions.select(:id))
           .excluding_pending.excluding_scheduled
    end

    def other_halves(half, in_vehicle)
      vehicles = family.accounts.where(accountable_type: "Vehicle")
      in_vehicles = Entry.where(account_id: vehicles.select(:id), entryable_type: "Transaction").select(:entryable_id)
      Transfer.confirmed.where(in_vehicle => in_vehicles).select(half)
    end

    def total_of(rows)
      Total.new(
        expense_money: Money.new(rows.sum { |row| row[1] }, family.currency),
        income_money: Money.new(rows.sum { |row| row[2] }, family.currency),
        count: rows.sum(&:last)
      )
    end
end
