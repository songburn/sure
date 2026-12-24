require "test_helper"

class Reports::CashFlowTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @account = @family.accounts.create!(name: "Checking", currency: "USD", balance: 0, accountable: Depository.new)
    @salary = @family.categories.create!(name: "Salary")
    @clothes = @family.categories.create!(name: "Clothes")
    @shoes = @family.categories.create!(name: "Shoes", parent: @clothes)
  end

  test "money goes from income through the middle to spending and what is left" do
    book(-4000, @salary)
    book 300, @clothes
    book 200, @shoes

    assert_equal [
      [ "Salary", center, 4000.0 ],
      [ center, "Clothes", 500.0 ],
      [ "Clothes", "Shoes", 200.0 ],
      [ center, left, 3500.0 ]
    ], links
  end

  test "a refund lowers its category" do
    book(-4000, @salary)
    book 500, @clothes
    book(-200, @clothes)

    assert_includes links, [ center, "Clothes", 300.0 ]
    assert_includes links, [ center, left, 3700.0 ]
    assert_not links.any? { |from, _, _| from == "Clothes" }
  end

  test "a category that got back more than it spent brings the rest in" do
    create_transaction(account: @account, date: 2.months.ago.to_date, amount: 500, category: @clothes)
    create_transaction(account: @account, date: 2.months.ago.to_date, amount: 100, category: @clothes)
    book(-500, @clothes)
    book 100, @clothes

    assert_equal [ [ "Clothes", center, 400.0 ], [ center, left, 400.0 ] ], links
  end

  test "income and spending without a category are both shown whole" do
    book(-1000, nil)
    book 300, nil

    assert_equal [ [ uncategorized, center, 1000.0 ], [ center, uncategorized, 300.0 ], [ center, left, 700.0 ] ], links
  end

  test "spending above income is covered by a deficit" do
    book(-100, @salary)
    book 250, @clothes

    assert_includes links, [ I18n.t("pages.dashboard.cashflow_preview.node_labels.deficit"), center, 150.0 ]
  end

  test "nothing to draw without operations" do
    assert_not flow.any?
  end

  test "what was left out of the statistics has a branch of its own and lowers what is left" do
    book(-4000, @salary)
    book 500, @clothes
    book(3000, @clothes).update!(excluded: true)
    book(-200, @salary).update!(excluded: true)

    assert_equal [
      [ "Salary", center, 4000.0 ],
      [ center, "Clothes", 500.0 ],
      [ outside, center, 200.0 ],
      [ center, outside, 3000.0 ],
      [ center, left, 700.0 ]
    ], links
  end

  private
    def center = I18n.t("pages.dashboard.cashflow_preview.node_labels.cash_flow")
    def left = I18n.t("pages.dashboard.cashflow_preview.node_labels.surplus")
    def outside = I18n.t("pages.dashboard.cashflow_preview.node_labels.outside_statistics")
    def uncategorized = Category.uncategorized.name

    def flow
      statement = IncomeStatement.new(@family)
      Reports::CashFlow.new(statement, period: Period.custom(start_date: 1.month.ago.to_date, end_date: Date.current), refunds: Reports::Refunds.new(statement))
    end

    def links
      chart = flow.chart
      chart[:links].map { |link| [ chart[:nodes][link[:source]][:name], chart[:nodes][link[:target]][:name], link[:value] ] }
    end

    def book(amount, category)
      create_transaction(account: @account, date: Date.current, amount: amount, category: category)
    end
end
