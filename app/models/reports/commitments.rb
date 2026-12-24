# The two lines under Reports: what the subscriptions cost, and how much of the period's
# spending went on trips.
class Reports::Commitments
  def initialize(user, period:, income_statement: nil)
    @user = user
    @family = user.family
    @period = period
    @income_statement = income_statement || @family.income_statement(user: user)
  end

  # A month of every active subscription, whatever its own rhythm. One in a currency with no
  # exchange rate is left out, as on the bills page.
  def subscriptions_monthly
    @subscriptions_monthly ||= subscriptions.reduce(Money.new(0, @family.currency)) do |sum, subscription|
      sum + subscription.monthly_equivalent_amount.abs.exchange_to(@family.currency)
    rescue Money::ConversionError
      sum
    end
  end

  def subscriptions_yearly
    subscriptions_monthly * 12
  end

  def trips_total
    @trips_total ||= if trip_tag_ids.any?
      totals = @income_statement.totals_for(@period, tag_ids: trip_tag_ids)
      totals.expense_money - totals.income_money +
        @income_statement.outside_statistics(period: @period, tag_ids: trip_tag_ids).net_expense_money
    else
      Money.new(0, @family.currency)
    end
  end

  # Percent of all spending in the period, net of refunds as in the summary. A trip costs what it
  # costs, so what the user left out of the statistics counts on both sides.
  def trips_share
    spent = @income_statement.totals_for(@period).expense_money.amount - Reports::Refunds.new(@income_statement).total(@period)
    spent += @income_statement.outside_statistics(period: @period).expense_money.amount
    spent.positive? ? trips_total.amount.to_f / spent * 100 : 0
  end

  private
    def subscriptions
      return [] if @family.recurring_transactions_disabled? || !@user.preview_features_enabled?

      @family.recurring_transactions.accessible_by(@user).bills.where(bill_type: "subscription")
    end

    def trip_tag_ids
      @trip_tag_ids ||= @family.trips.pluck(:tag_id)
    end
end
