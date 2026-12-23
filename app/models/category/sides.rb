# Whether a category is for spending or for income. Nobody sets that: most of its operations tell.
# Sides only arrange lists; a refund is income in a category of spending, and that stays possible.
class Category::Sides
  def initialize(family)
    @family = family
  end

  # @return ["outflow", "inflow", nil] as `nature` in the form of an operation; nil while nothing tells
  def of(category)
    side_of(tallies[category.id]) || of_root(category.parent_id || category.id)
  end

  # Splits Category::Group's into those with something for the side, or never used yet, and the rest.
  def split(groups, nature)
    groups.partition do |group|
      sides = [ group.category, *group.subcategories ].filter_map { |category| of(category) }
      sides.empty? || sides.include?(nature)
    end
  end

  private
    # A category and its subcategories together.
    def of_root(id)
      family_ids = [ id, *children.fetch(id, []) ]
      side_of(family_ids.filter_map { |member| tallies[member] }.transpose.map(&:sum))
    end

    def side_of(tally)
      spent, received = tally
      return if spent == received

      spent > received ? "outflow" : "inflow"
    end

    def children
      @children ||= @family.categories.where.not(parent_id: nil).pluck(:parent_id, :id)
        .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
    end

    # Category id => [ operations that spent, operations that received ]
    def tallies
      @tallies ||= @family.transactions
        .where.not(category_id: nil)
        .where.not(kind: Transaction::TRANSFER_KINDS)
        .group(:category_id)
        .pluck(
          :category_id,
          Arel.sql("COUNT(*) FILTER (WHERE entries.amount > 0)"),
          Arel.sql("COUNT(*) FILTER (WHERE entries.amount < 0)")
        )
        .to_h { |id, spent, received| [ id, [ spent, received ] ] }
    end
end
