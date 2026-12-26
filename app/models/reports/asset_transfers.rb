# Money moved between the accounts one pays from and what keeps its value: vehicles, investments. It is
# no spending, but it is gone from the accounts. A subclass says which operations of the paying
# accounts these are.
class Reports::AssetTransfers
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

    # Types of the accounts one pays from.
    def paying_types
      raise NotImplementedError
    end

    # The halves in the paying accounts.
    def transactions
      raise NotImplementedError
    end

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

    def entries
      accounts = user.finance_accounts.visible.included_in_reports.where(accountable_type: paying_types)
      scope = tag_ids.present? ? transactions.with_any_tag(tag_ids) : transactions

      Entry.where(account_id: accounts.select(:id), entryable_type: "Transaction", entryable_id: scope.select(:id))
           .excluding_pending.excluding_scheduled
    end

    # The halves of transfers whose other half, `half_there`, is in an account of these types.
    def other_halves(half, half_there, types)
      there = Entry.where(account_id: family.accounts.where(accountable_type: types).select(:id), entryable_type: "Transaction")
      Transfer.confirmed.where(half_there => there.select(:entryable_id)).select(half)
    end

    def total_of(rows)
      Total.new(
        expense_money: Money.new(rows.sum { |row| row[1] }, family.currency),
        income_money: Money.new(rows.sum { |row| row[2] }, family.currency),
        count: rows.sum(&:last)
      )
    end
end
