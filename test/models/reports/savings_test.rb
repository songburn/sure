require "test_helper"

class Reports::SavingsTest < ActiveSupport::TestCase
  TODAY = Date.new(2026, 12, 10)

  setup do
    @family = families(:empty)
    @user = users(:empty)
    @checking = account("Checking", Depository.new)
  end

  test "the change is from the day before the period, so its first day counts" do
    balances @checking, "2026-11-30" => 1000, "2026-12-01" => 1500, "2026-12-10" => 1250

    assert_equal Money.new(1250, "USD"), savings.balance
    assert_equal 25.0, savings.change
  end

  test "a period that is over ends with what there was then" do
    balances @checking, "2026-10-31" => 1000, "2026-11-20" => 900, "2026-12-10" => 5000

    november = savings(Date.new(2026, 11, 1), Date.new(2026, 11, 30))
    assert_equal Money.new(900, "USD"), november.balance
    assert_equal(-10.0, november.change)
  end

  test "only cash accounts count, as in the cash group of net worth" do
    balances @checking, "2026-12-01" => 1000
    balances account("Card", CreditCard.new), "2026-12-01" => 300
    balances account("Broker", Investment.new), "2026-12-01" => 7000
    balances account("Left out", Depository.new, exclude_from_reports: true), "2026-12-01" => 50

    assert_equal Money.new(1000, "USD"), savings.balance
  end

  test "nothing before the period leaves nothing to compare with" do
    balances @checking, "2026-12-05" => 1000

    assert_nil savings.change
  end

  test "a period that has not begun has what there is today" do
    balances @checking, "2026-12-10" => 1000

    assert_equal Money.new(1000, "USD"), savings(Date.new(2027, 1, 1), Date.new(2027, 1, 31)).balance
  end

  private
    def savings(from = TODAY.beginning_of_month, to = TODAY.end_of_month)
      Reports::Savings.new(@family, user: @user, period: Period.custom(start_date: from, end_date: to), today: TODAY)
    end

    def account(name, accountable, **attributes)
      @family.accounts.create!(name: name, currency: "USD", balance: 0, accountable: accountable, owner: @user, **attributes)
    end

    def balances(account, amounts)
      factor = account.liability? ? -1 : 1
      amounts.each do |date, amount|
        account.balances.create!(date: date, balance: amount, start_cash_balance: amount, start_non_cash_balance: 0, flows_factor: factor, currency: "USD")
      end
    end
end
