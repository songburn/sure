require "test_helper"

class Reports::VehicleTradesTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
    @bank = accounts(:depository)
    @car = accounts(:vehicle)
    @period = Period.custom(start_date: 1.month.ago.beginning_of_month.to_date, end_date: Date.current)
  end

  test "counts what was paid for vehicles and got for them, once each" do
    move @bank, @car, 30_000
    move @car, @bank, 4_000

    total = trades.total(@period)
    assert_equal [ 30_000, 4_000, 26_000, 2 ], [ total.expense_money, total.income_money, total.net_expense_money ].map { |money| money.amount.to_i } + [ total.count ]
  end

  test "gives the months apart" do
    move @bank, @car, 30_000, on: 1.month.ago.beginning_of_month.to_date

    assert_equal [ 1.month.ago.beginning_of_month.to_date ], trades.by_month(@period).keys
  end

  test "leaves out other transfers, other days and what does not touch an account one pays from" do
    move @bank, accounts(:credit_card), 100
    move @bank, @car, 30_000, on: 3.months.ago.to_date
    move accounts(:loan), @car, 10_000

    assert_not trades.total(@period).any?
  end

  test "follows the tags of the report" do
    transfer = move @bank, @car, 30_000
    transfer.outflow_transaction.update!(tags: [ tags(:one) ])

    assert trades(tag_ids: [ tags(:one).id ]).total(@period).any?
    assert_not trades(tag_ids: [ tags(:two).id ]).total(@period).any?
  end

  test "is no spending and has its own branch in the cash flow" do
    statement = @family.income_statement(user: @user)
    before = statement.expense_totals(period: @period).total
    move @bank, @car, 30_000
    statement = IncomeStatement.new(@family, user: @user)

    assert_equal before, statement.expense_totals(period: @period).total

    flow = Reports::CashFlow.new(statement, period: @period, refunds: Reports::Refunds.new(statement), vehicle_trades: trades).chart
    node = flow[:nodes].index { |candidate| candidate[:id] == "vehicle_bought_node" }
    assert_equal 30_000.0, flow[:links].find { |link| link[:target] == node }[:value]
  end

  private
    def trades(**options) = Reports::VehicleTrades.new(@family, user: @user, **options)

    def move(from, to, amount, on: Date.current)
      Transfer::Creator.new(family: @family, source_account_id: from.id, destination_account_id: to.id, date: on, amount: amount).create
    end
end
