# Where the money came from and where it went, for the sankey-chart controller: categories of
# income, the flow in the middle, categories of spending with their subcategories, and what is
# left. The two sides add up to the summary above the report: income and spending of a category
# are not set off against each other, except that a refund lowers the spending it belongs to.
class Reports::CashFlow
  OUTSIDE_COLOR = "var(--color-gray-500)".freeze

  # own: booked on the category itself; subcategories: { category => amount }.
  Group = Data.define(:category, :own, :subcategories) do
    def total = own + subcategories.values.sum
  end

  def initialize(statement, period:, refunds:)
    @statement = statement
    @period = period
    @refunds = refunds
  end

  def any?
    chart[:links].any?
  end

  def chart
    @chart ||= build_chart
  end

  private
    attr_reader :statement, :period, :refunds

    def build_chart
      @nodes, @links = [], []
      income, spending = groups(incoming), groups(outgoing)
      invested = statement.invested_total(period: period).amount.to_d
      outside = statement.outside_statistics(period: period)
      outside_in, outside_out = outside.income_money.amount.to_d, outside.expense_money.amount.to_d
      total_in, total_out = income.sum(&:total), spending.sum(&:total)
      all = [ total_in + outside_in, total_out + invested + outside_out ].max
      left = total_in + outside_in - total_out - invested - outside_out

      unless all.zero?
        center = add_node("cash_flow_node", label(:cash_flow), all, all, "var(--color-success)")
        income.each { |group| add_group(group, "income", total_in) { |node| [ node, center ] } }
        spending.each { |group| add_group(group, "expense", total_out) { |node| [ center, node ] } }
        # Left out of the statistics by the user, so not in a category, but money all the same.
        add_link(add_node("outside_in_node", label(:outside_statistics), outside_in, all, OUTSIDE_COLOR), center) if outside_in.positive?
        add_link(center, add_node("outside_out_node", label(:outside_statistics), outside_out, all, OUTSIDE_COLOR)) if outside_out.positive?
        if invested.positive?
          add_link(center, add_node("invested_node", label(:invested), invested, all, IncomeStatement::Sankey::INVESTED_COLOR))
        end
        add_link(center, add_node("surplus_node", label(:surplus), left, all, "var(--color-success)")) if left.positive?
        # Spending more than came in is no trouble by itself: the rest was earned before. Blue tells
        # it from income, which is often green.
        add_link(add_node("savings_node", I18n.t("reports.compact.savings"), -left, all, "var(--color-info)"), center) if left.negative?
      end

      { nodes: @nodes, links: @links }
    end

    # Spending by category, less what came back. A category that got more back than it spent
    # stands among the income instead.
    def outgoing
      net_spending.select { |_, amount| amount.positive? }
    end

    def incoming
      own_amounts(statement.income_totals(period: period)).reject { |category, _| refunds.of?(category) }
        .merge(net_spending.select { |_, amount| amount.negative? }.transform_values(&:-@)) { |_, income, back| income + back }
    end

    def net_spending
      @net_spending ||= begin
        returned = own_amounts(statement.income_totals(period: period)).select { |category, _| refunds.of?(category) }
        own_amounts(statement.expense_totals(period: period)).merge(returned.transform_values(&:-@)) { |_, spent, back| spent + back }
      end
    end

    # { category => what is booked on it, without its subcategories }
    def own_amounts(totals)
      by_parent = totals.category_totals.group_by { |row| row.category.parent_id }
      totals.category_totals.to_h do |row|
        subcategories = row.category.synthetic? ? [] : by_parent.fetch(row.category.id, [])
        [ row.category, row.total.to_d - subcategories.sum { |sub| sub.total.to_d } ]
      end.reject { |_, amount| amount.zero? }
    end

    def groups(amounts)
      amounts.group_by { |category, _| category.parent || category }.map do |main, rows|
        own, subcategories = rows.partition { |category, _| category == main }
        Group.new(category: main, own: own.sum { |_, amount| amount }, subcategories: subcategories.sort_by { |_, amount| -amount }.to_h)
      end.sort_by { |group| -group.total }
    end

    # The block tells which way the money goes between the category and the middle.
    def add_group(group, side, side_total)
      node = add_category(group.category, side, group.total, side_total)
      add_link(*yield(node), color: @nodes[node][:color])

      group.subcategories.each do |category, amount|
        sub = add_category(category, "#{side}_sub", amount, group.total)
        add_link(*(side == "income" ? [ sub, node ] : [ node, sub ]), value: amount, color: @nodes[sub][:color])
      end
    end

    def add_category(category, side, amount, whole)
      add_node("#{side}_#{category.id || category.name}", category.name, amount, whole, category.theme_color, category.filter_value)
    end

    def add_node(id, name, amount, whole, color, filter_value = nil)
      @nodes << { id: id, name: name, filter_value: filter_value, value: amount.to_f.round(2), percentage: (amount / whole * 100).to_f.round(1), color: color }
      @nodes.size - 1
    end

    # Without a value of its own a link carries all of its outer node.
    def add_link(source, target, value: nil, color: nil)
      outer = @nodes[source][:id] == "cash_flow_node" ? @nodes[target] : @nodes[source]
      @links << { source: source, target: target, value: value ? value.to_f.round(2) : outer[:value], percentage: outer[:percentage], color: color || outer[:color] }
    end

    def label(name)
      I18n.t("pages.dashboard.cashflow_preview.node_labels.#{name}")
    end
end
