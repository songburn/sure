require "test_helper"

class Reports::InvestmentTransfersTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @family.update!(investment_contributions_as_spending: false)
    @bank = accounts(:depository)
    @broker = accounts(:investment)
    @period = Period.custom(start_date: 1.month.ago.beginning_of_month.to_date, end_date: Date.current)
    @before = transfers.total(@period)
  end

  test "counts what went into investments and came back, once each" do
    move @bank, @broker, 5_000
    move @bank, accounts(:crypto), 1_000
    move @broker, @bank, 700

    assert_equal [ 6_000, 700, 3 ], added
  end

  test "what went in is what the cash flow draws" do
    move @bank, @broker, 5_000
    move @bank, accounts(:crypto), 1_000

    assert_equal IncomeStatement.new(@family, user: @user).invested_total(period: @period), transfers.total(@period).expense_money
  end

  test "leaves out moves between investments, other transfers and those taken for plain ones" do
    move @broker, accounts(:crypto), 300
    move @bank, accounts(:credit_card), 100
    move(@bank, @broker, 5_000).update_investment_contribution!(false)

    assert_equal [ 0, 0, 0 ], added
  end

  test "has nothing to add where contributions are spending" do
    move @bank, @broker, 5_000
    @family.update!(investment_contributions_as_spending: true)

    assert_not transfers.total(@period).any?
  end

  test "follows the tags of the report" do
    move(@bank, @broker, 5_000).outflow_transaction.update!(tags: [ tags(:one) ])

    assert_equal 5_000, transfers(tag_ids: [ tags(:one).id ]).total(@period).expense_money.amount
    assert_not transfers(tag_ids: [ tags(:two).id ]).total(@period).any?
  end

  private
    def transfers(**options) = Reports::InvestmentTransfers.new(@family, user: @user, **options)

    # Beside what the fixtures have already: out, back, how many.
    def added
      total = transfers.total(@period)
      [ (total.expense_money - @before.expense_money).amount, (total.income_money - @before.income_money).amount, total.count - @before.count ]
    end

    def move(from, to, amount, on: Date.current)
      Transfer::Creator.new(family: @family, source_account_id: from.id, destination_account_id: to.id, date: on, amount: amount).create
    end
end
