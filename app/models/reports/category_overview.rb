# What the categories section of Reports shows: the main expense categories as a treemap, and
# beside a category in the list, how far it is from normal when that is worth a remark.
#
# `groups` are the report's breakdown (ReportsController#build_transactions_breakdown);
# `comparison` is IncomeStatement::SpendingComparison, or nil without preview features.
class Reports::CategoryOverview
  # Categories below this share of the spending go into one tile.
  MIN_TILE_SHARE = 0.025
  # A change is worth a remark from this fraction of normal and this share of the spending.
  NOTABLE_CHANGE = 0.15
  NOTABLE_SHARE = 0.01

  Rest = Data.define(:count, :total)

  attr_reader :total

  def initialize(groups:, comparison: nil)
    @groups = groups.select { |group| group[:type] == "expense" && group[:total].positive? }.sort_by { |group| -group[:total] }
    @comparison = comparison if comparison&.comparable?
    @total = @groups.sum { |group| group[:total] }
  end

  def tiles
    Reports::Treemap.new(tile_items).tiles
  end

  def share(amount)
    total.zero? ? 0 : amount.to_f / total * 100
  end

  # How far the spending is from normal for as many days as the report covers so far, in percent of
  # normal. Both come from the comparison, which counts them the same way. Nil without a normal.
  def change_from_normal
    normal = @comparison&.normal_total
    (@comparison.total - normal) / normal * 100 if normal&.positive?
  end

  # The time «normal» is taken from.
  def baseline_period
    @comparison&.baseline_period
  end

  def in_progress?
    @comparison&.in_progress?
  end

  # Signed difference from normal, nil when it is small or unknown.
  def notable_change(category_id)
    row = rows_by_category[category_id]
    return unless row&.change
    return if row.change.abs < total * NOTABLE_SHARE
    return if row.ratio && row.ratio.abs < NOTABLE_CHANGE

    row.change
  end

  private
    def tile_items
      large, small = @groups.partition { |group| group[:total] >= total * MIN_TILE_SHARE }
      large, small = @groups, [] if small.size < 2
      return large.map { |group| [ group, group[:total] ] } if small.empty?

      rest = Rest.new(count: small.size, total: small.sum { |group| group[:total] })
      large.map { |group| [ group, group[:total] ] } << [ rest, rest.total ]
    end

    def rows_by_category
      @rows_by_category ||= (@comparison&.rows || []).index_by { |row| row.category.id || :uncategorized }
    end
end
