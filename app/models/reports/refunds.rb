# Money back for a purchase: income booked in a category of spending. Reports take it off the
# spending of that category instead of adding it to income. Which categories are for spending,
# Category::Sides tells; one used as often for the one as for the other counts as spending.
class Reports::Refunds
  def initialize(statement, tag_ids: nil)
    @statement = statement
    @tag_ids = tag_ids
    @rows = {}
  end

  # Whether income in this category is money back.
  def of?(category)
    category.present? && !category.synthetic? && sides.of(category) != "inflow"
  end

  def total(period)
    rows(period).sum { |row| row.total.to_d }
  end

  # @return [Hash{Date => BigDecimal}]
  def by_day(period)
    sums(period, &:date)
  end

  # @return [Hash{Date => BigDecimal}] by the first day of the month
  def by_month(period)
    sums(period) { |row| row.date.beginning_of_month }
  end

  private
    attr_reader :statement, :tag_ids

    def sums(period, &key)
      rows(period).group_by(&key).transform_values { |rows| rows.sum { |row| row.total.to_d } }
    end

    def rows(period)
      @rows[[ period.start_date, period.end_date ]] ||=
        statement.daily_income_by_category(period: period, tag_ids: tag_ids).select { |row| of?(categories[row.category_id]) }
    end

    def categories
      @categories ||= statement.family.categories.index_by(&:id)
    end

    def sides
      @sides ||= Category::Sides.new(statement.family)
    end
end
