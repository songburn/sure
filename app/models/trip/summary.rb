# What a trip cost, counted the way Reports count spending (same accounts, exclusions and
# exchange rates), and with what the user left out of the statistics: a trip costs what it costs.
# Money that came back is subtracted from its category.
class Trip::Summary
  CategoryRow = Data.define(:category, :total, :count, :subcategories)

  attr_reader :trip, :user

  def initialize(trip, user:)
    @trip = trip
    @user = user
  end

  def total
    money(net(rows))
  end

  # Spending dated within the trip; the rest was paid in advance or afterwards.
  def total_on_the_way
    @total_on_the_way ||= money(net(rows_for(scope.where(entries: { date: trip.dates }))))
  end

  def total_outside_dates
    total - total_on_the_way
  end

  def per_day
    money(total_on_the_way.amount / trip.days_passed) if trip.days_passed.positive?
  end

  # Main categories, the largest first, each with its subcategories.
  def categories
    @categories ||= rows.group_by { |row| row.parent_category_id || row.category_id }
      .map { |category_id, group| category_row(category_id, group) }
      .sort_by { |row| -row.total.amount }
  end

  # Spending in other currencies, as it was paid.
  def foreign_totals
    @foreign_totals ||= scope.in_and_outside_statistics(family)
      .where(entries: { account_id: income_statement.eligible_accounts.select(:id) })
      .where.not(kind: Transaction::BUDGET_EXCLUDED_KINDS)
      .where.not(entries: { currency: family.currency })
      .group("entries.currency").sum("entries.amount")
      .map { |currency, amount| Money.new(amount, currency) }
      .sort_by { |sum| -sum.amount }
  end

  # True when some spending has no exchange rate, so the total is too low.
  def missing_rates?
    foreign_totals.any? { |sum| ExchangeRate.find_stored_rate(from: sum.currency.iso_code, to: family.currency).nil? }
  end

  private
    def family = trip.family

    def income_statement
      @income_statement ||= IncomeStatement.new(family, user: user)
    end

    def scope
      family.transactions.visible.excluding_pending.merge(Entry.excluding_scheduled).with_any_tag([ trip.tag_id ])
    end

    def rows
      @rows ||= rows_for(scope)
    end

    def rows_for(transactions)
      [ [ transactions, false ], [ transactions.outside_statistics(family), true ] ].flat_map do |counted, outside_statistics|
        IncomeStatement::Totals.new(
          family,
          transactions_scope: counted,
          date_range: trip.dates,
          included_account_ids: income_statement.eligible_accounts.pluck(:id),
          outside_statistics: outside_statistics
        ).call
      end
    end

    def net(rows)
      rows.sum { |row| row.classification == "income" ? -row.total : row.total }
    end

    def count(rows) = rows.sum(&:transactions_count).to_i

    def category_row(category_id, group)
      own, nested = group.partition { |row| row.category_id == category_id }
      subcategories = nested.group_by(&:category_id).map do |id, subgroup|
        CategoryRow.new(category: category_for(id), total: money(net(subgroup)), count: count(subgroup), subcategories: [])
      end

      CategoryRow.new(
        category: category_for(category_id),
        total: money(net(own + nested)),
        count: count(group),
        subcategories: subcategories.sort_by { |row| -row.total.amount }
      )
    end

    def category_for(id)
      @categories_by_id ||= family.categories.index_by(&:id)
      id ? @categories_by_id.fetch(id) : family.categories.uncategorized
    end

    def money(amount)
      Money.new(amount, family.currency)
    end
end
