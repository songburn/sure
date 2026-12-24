require "test_helper"

class Transaction::ListChunkTest < ActiveSupport::TestCase
  include EntriesTestHelper

  setup do
    @family = families(:empty)
    @account = @family.accounts.create!(name: "Card", balance: 0, currency: "USD", accountable: Depository.new)
    @today = Date.new(2026, 5, 20)
  end

  test "ends where a day does" do
    3.times { add @today }
    4.times { add @today - 1 }
    add @today - 2

    chunk = chunk(size: 5)
    assert_equal 7, chunk.transactions.count
    assert_equal @today - 1, chunk.last_day
    assert chunk.more?
  end

  test "the next one begins after that day and the last one says there is no more" do
    2.times { add @today }
    oldest = add(@today - 3)

    chunk = chunk(size: 5, before: @today)
    assert_equal [ oldest.transaction ], chunk.transactions.to_a
    assert_not chunk.more?
  end

  test "a list that is exactly full has no more" do
    2.times { add @today }
    assert_not chunk(size: 2).more?
  end

  test "goes down to the day asked for, and never stops earlier than usual" do
    5.times { |i| add @today - i }

    assert_equal 4, chunk(size: 1, since: @today - 3).transactions.count
    assert_equal 3, chunk(size: 3, since: @today).transactions.count
  end

  test "a transfer whose sides are days apart is listed once" do
    savings = @family.accounts.create!(name: "Savings", balance: 0, currency: "USD", accountable: Depository.new)
    outflow = add(@today - 2)
    inflow = create_transaction(account: savings, date: @today, amount: -10)
    Transfer.create!(outflow_transaction: outflow.transaction, inflow_transaction: inflow.transaction)

    assert_equal [ outflow.transaction ], chunk(size: 5).transactions.to_a
    only_savings = Transaction::ListChunk.new(scope.where(entries: { account_id: savings.id }), size: 5)
    assert_equal [ inflow.transaction ], only_savings.transactions.to_a
  end

  test "nothing to list" do
    assert_empty chunk(size: 5).transactions
    assert_not chunk(size: 5).more?
  end

  private
    def add(date) = create_transaction(account: @account, date: date, amount: 10)

    def scope = Transaction::Search.new(@family).transactions_scope

    def chunk(**options) = Transaction::ListChunk.new(scope, **options)
end
