# What the family has in its cash accounts at the end of a period, and how that changed over it:
# the same accounts as the cash group of net worth, without cards, loans and investments.
class Reports::Savings
  def initialize(family, user:, period:, today: Date.current)
    @family = family
    @user = user
    @period = period
    @today = today
  end

  # What there is now, for a period that is not over.
  def balance
    trend.current
  end

  # In percent of what there was before the period began, so that its first day counts too.
  # Nil when there was nothing to compare with.
  def change
    trend.percent if trend.percent.finite?
  end

  private
    attr_reader :family, :user, :period, :today

    def trend
      @trend ||= BalanceSheet::NetWorthSeriesBuilder
        .new(family, user: user, accounts: family.accounts.where(accountable_type: "Depository"))
        .net_worth_series(period: Period.custom(start_date: [ period.start_date - 1.day, last_day ].min, end_date: last_day))
        .trend
    end

    def last_day
      [ period.end_date, today ].min
    end
end
