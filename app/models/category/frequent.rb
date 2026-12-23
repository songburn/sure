# The categories a user's accounts used most lately, for one-tap choice. Room left is filled with
# the other categories of the side.
class Category::Frequent
  PERIOD = 90.days
  LIMIT = 7

  def initialize(user)
    @user = user
  end

  # @param nature [String] "outflow" or "inflow", as in the form of an operation
  def for(nature)
    ids = Transaction.joins(:entry)
      .where(kind: "standard", entries: { account_id: @user.accessible_accounts.select(:id), date: PERIOD.ago.to_date.. })
      .where(nature == "inflow" ? "entries.amount < 0" : "entries.amount > 0")
      .where.not(category_id: nil)
      .group(:category_id)
      .order(Arel.sql("COUNT(*) DESC, category_id"))
      .limit(LIMIT)
      .pluck(:category_id)

    recent = @user.family.categories.where(id: ids).in_order_of(:id, ids).to_a
    return recent if recent.size == LIMIT

    (recent | sides.categories_of(nature)).first(LIMIT)
  end

  private
    def sides
      @sides ||= Category::Sides.new(@user.family)
    end
end
