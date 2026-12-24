# Every regular payment whatever its month, with what they cost together. Income has a page of its
# own, the income plan.
class Bills::RegularList
  Group = Data.define(:name, :series, :total)

  # Folded groups: nothing in them is being paid now.
  FOLDED = %i[paused finished].freeze

  def initialize(user)
    @user = user
    @family = user.family
  end

  # Groups with something in them, the dearest payments first. `total` is a month of the group, nil
  # where nothing is being paid or the money stays in the family.
  def groups
    @groups ||= %i[subscriptions bills transfers paused finished].filter_map do |name|
      series = by_group[name]
      next if series.blank?

      Group.new(name: name, series: series.sort_by { |item| -monthly_value(item) },
                total: (total_of(series) if name.in?(%i[subscriptions bills])))
    end
  end

  # Nothing current. What was finished or dismissed does not count.
  def none?
    by_group.except(:finished).empty?
  end

  # How many payments the totals cover.
  def count
    paying.size
  end

  def monthly_total
    @monthly_total ||= total_of(paying)
  end

  def yearly
    monthly_total.money * 12
  end

  # The next payment from today on; one that is late has its place in the month.
  def next_date(series)
    due_dates(series).find { |date| date >= Date.current } || due_dates(series).last
  end

  private
    attr_reader :user, :family

    def paying
      by_group.values_at(:subscriptions, :bills).compact.flatten
    end

    def by_group
      @by_group ||= all_series.group_by { |series| group_of(series) }
    end

    def all_series
      family.recurring_transactions
            .accessible_by(user)
            .where.not(status: :suggested)
            .not_typed_income
            .where("recurring_transactions.amount > 0")
            .includes(:category, :merchant, :recurrence_rules, :recurring_price_changes)
            .to_a
    end

    def group_of(series)
      return :finished if series.ended? || paid_off?(series)
      return :paused unless series.active?
      return :transfers unless payable_ids.include?(series.id)

      series.typed_subscription? ? :subscriptions : :bills
    end

    # A single payment or an instalment plan with nothing left to pay stays active in the database.
    def paid_off?(series)
      series.active? && !series.ends_never? && due_dates(series).empty?
    end

    def payable_ids
      @payable_ids ||= family.recurring_transactions.obligations(%w[CreditCard Loan]).pluck(:id).to_set
    end

    # The dates still open, soonest first.
    def due_dates(series)
      @due_dates ||= family.recurring_occurrences.open_status
                           .pluck(:recurring_transaction_id, Arel.sql(RecurringOccurrence::EFFECTIVE_DUE_ON_SQL))
                           .group_by(&:first)
                           .transform_values { |pairs| pairs.map(&:last).sort }
      @due_dates.fetch(series.id, [])
    end

    def monthly_value(series)
      series.monthly_equivalent_amount.exchange_to(family.currency).amount
    rescue Money::ConversionError
      0
    end

    def total_of(series)
      Bills::Total.new(series.map(&:monthly_equivalent_amount), currency: family.currency)
    end
end
