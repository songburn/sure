# Whether a category is for spending, for income or for transfers. Nobody sets that: most of its
# operations tell. Sides only arrange lists; a refund is income in a category of spending, and that
# stays possible.
class Category::Sides
  ALL = %w[outflow inflow transfer].freeze

  # The side of an operation, to arrange categories for it.
  def self.of_entry(entry)
    return "transfer" if entry.transaction.transfer?

    entry.amount.negative? ? "inflow" : "outflow"
  end

  def initialize(family)
    @family = family
  end

  # @return [String, nil] one of ALL; nil while nothing tells
  def of(category)
    own = tallies[category.id]
    together = tally_of_root(category.parent_id || category.id)

    money_side(own) || money_side(together) || ("transfer" if only_transfers?(own) || only_transfers?(together))
  end

  # Category::Group's by side, the given one first. It takes every group with something for it, and
  # those never used yet.
  # @return [Hash{String => Array<Category::Group>}]
  def arrange(groups, first)
    order = [ first, *ALL.without(first) ]
    order.index_with { [] }.tap do |sections|
      groups.each do |group|
        sides = [ group.category, *group.subcategories ].filter_map { |category| of(category) }
        sections[order.find { |side| sides.include?(side) } || first] << group
      end
    end
  end

  # The categories of a side, the most used ever first.
  def categories_of(side)
    @family.categories.alphabetically.select { |category| of(category) == side }
      .sort_by.with_index { |category, index| [ -tallies.fetch(category.id, []).sum, index ] }
  end

  private
    def money_side(tally)
      spent, received = tally
      return if spent == received

      spent > received ? "outflow" : "inflow"
    end

    def only_transfers?(tally)
      tally.present? && tally.first(2).sum.zero?
    end

    # A category and its subcategories together.
    def tally_of_root(id)
      [ id, *children.fetch(id, []) ].filter_map { |member| tallies[member] }.transpose.map(&:sum).presence
    end

    def children
      @children ||= @family.categories.where.not(parent_id: nil).pluck(:parent_id, :id)
        .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
    end

    # Category id => how many operations [ spent, received, moved between accounts ]
    def tallies
      @tallies ||= @family.transactions
        .where.not(category_id: nil)
        .group(:category_id, :kind)
        .pluck(
          :category_id,
          :kind,
          Arel.sql("COUNT(*) FILTER (WHERE entries.amount > 0)"),
          Arel.sql("COUNT(*) FILTER (WHERE entries.amount < 0)")
        )
        .each_with_object({}) do |(id, kind, spent, received), counts|
          tally = Transaction::TRANSFER_KINDS.include?(kind) ? [ 0, 0, spent + received ] : [ spent, received, 0 ]
          counts[id] = counts.fetch(id, [ 0, 0, 0 ]).zip(tally).map(&:sum)
        end
    end
end
