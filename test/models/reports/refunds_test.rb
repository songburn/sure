require "test_helper"

class Reports::RefundsTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @account = @family.accounts.create!(name: "Checking", currency: "USD", balance: 0, accountable: Depository.new)
    @clothes = @family.categories.create!(name: "Clothes")
    @shoes = @family.categories.create!(name: "Shoes", parent: @clothes)
    @salary = @family.categories.create!(name: "Salary")
    @year = Period.custom(start_date: "2026-01-01".to_date, end_date: "2026-12-31".to_date)

    book 500, "2026-03-02", @clothes
    book 300, "2026-04-02", @clothes
    book 20, "2026-04-03", @clothes
    2.times { book 90, "2026-04-03", @shoes }
    book(-200, "2026-03-20", @clothes)
    book(-50, "2026-04-05", @shoes)
    book(-4000, "2026-03-01", @salary)
    book(-70, "2026-03-03", nil)
  end

  test "money that comes back to a category of spending is a refund, other income is not" do
    assert_equal 250, refunds.total(@year)
    assert_equal({ "2026-03-01".to_date => 200, "2026-04-01".to_date => 50 }, refunds.by_month(@year))
    assert_equal({ "2026-03-20".to_date => 200, "2026-04-05".to_date => 50 }, refunds.by_day(@year))
  end

  test "a category that mostly brings money in keeps its income" do
    book 10, "2026-05-01", @salary
    book(-4000, "2026-04-01", @salary)

    assert_not refunds.of?(@salary)
    assert refunds.of?(@clothes)
    assert_not refunds.of?(Category.uncategorized)
  end

  test "a purchase and its refund alone make a category of spending" do
    gifts = @family.categories.create!(name: "Gifts")
    book 80, "2026-06-01", gifts
    book(-80, "2026-06-02", gifts)

    assert refunds.of?(gifts)
  end

  test "only operations with the tag count under a tag filter" do
    tag = @family.tags.create!(name: "Trip")
    create_transaction(account: @account, date: "2026-03-22", amount: -30, category: @clothes, tags: [ tag ])

    assert_equal 30, Reports::Refunds.new(IncomeStatement.new(@family), tag_ids: [ tag.id ]).total(@year)
  end

  private
    def refunds = Reports::Refunds.new(IncomeStatement.new(@family))

    def book(amount, date, category)
      create_transaction(account: @account, date: date, amount: amount, category: category)
    end
end
