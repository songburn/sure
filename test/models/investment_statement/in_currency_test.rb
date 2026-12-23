require "test_helper"

class InvestmentStatement::InCurrencyTest < ActiveSupport::TestCase
  setup do
    @user = users(:empty)
    @family = @user.family
    @security = Security.create!(ticker: "FUND", name: "Fund", offline: true)
    @account = @family.accounts.create!(owner: @user, name: "Broker", balance: 0, currency: "USD", accountable: Investment.new)
    @account.set_opening_anchor_balance(balance: 200, date: 31.days.ago.to_date)
    (0..31).each { |i| Security::Price.create!(security: @security, date: i.days.ago.to_date, price: 150, currency: "USD") }
    { 40 => 0.5, 10 => 1, 0 => 0.8 }.each { |ago, rate| ExchangeRate.create!(from_currency: "USD", to_currency: "EUR", date: ago.days.ago.to_date, rate: rate) }
    buy(30.days.ago.to_date, 1)
    buy(5.days.ago.to_date, 1)
    Balance::Materializer.new(@account.reload, strategy: :forward).materialize_balances
  end

  test "what was paid converts at the rate of each purchase, the value at today's" do
    row = statement("EUR").holdings_table_rows.sole

    # 100 at 0.5 and 100 at 1, now 300 at 0.8.
    assert_equal Money.new(240, "EUR"), row.amount
    assert_equal Money.new(150, "EUR"), row.unrealized.previous
    assert_equal Money.new(75, "EUR"), row.avg_cost
    assert_equal Money.new(90, "EUR"), statement("EUR").unrealized_gains_trend.value
    assert_equal Money.new(240, "EUR"), statement("EUR").portfolio_value_money
  end

  test "a position reads the same as its row" do
    in_euro = statement("EUR")
    holding = in_euro.holdings_table_rows.sole.positions.sole

    assert_equal Money.new(240, "EUR"), in_euro.position_value(holding)
    assert_equal Money.new(75, "EUR"), in_euro.position_avg_cost(holding)
    assert_equal Money.new(90, "EUR"), in_euro.position_trend(holding).value
    assert_equal Money.new(240, "EUR"), in_euro.account_balance(@account)
  end

  test "in the account's own currency it is the ordinary statement" do
    ordinary = InvestmentStatement.new(@family, user: @user)

    assert_equal ordinary.unrealized_gains_trend.value, statement("USD").unrealized_gains_trend.value
    assert_equal ordinary.portfolio_value_money, statement("USD").portfolio_value_money
  end

  test "a purchase older than any rate converts at today's" do
    ExchangeRate.where(date: 40.days.ago.to_date).delete_all

    assert_equal Money.new(160, "EUR"), statement("EUR").unrealized_gains_trend.previous
  end

  test "without a rate an account keeps its own currency" do
    ExchangeRate.stubs(:provider).returns(nil)

    assert_equal @account.reload.balance_money, statement("PLN").account_balance(@account)
  end

  test "the value over time starts with the first account and is converted day by day" do
    series = statement("EUR").value_series(period: Period.all_time)

    assert_equal @account.balances.minimum(:date), series.values.first.date
    assert_equal Money.new(240, "EUR"), series.values.last.value
  end

  private
    def statement(currency)
      InvestmentStatement::InCurrency.new(@family, currency: currency, user: @user)
    end

    def buy(date, qty)
      @account.entries.create!(name: "Buy", date: date, amount: qty * 100, currency: "USD",
                               entryable: Trade.new(security: @security, qty: qty, price: 100, currency: "USD", investment_activity_label: "Buy"))
    end
end
