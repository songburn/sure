require "test_helper"

class Family::FrequentCurrenciesTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @family = @user.family
    @account = accounts(:depository)
    Entry.delete_all
    @family.accounts.update_all(currency: "USD")
    @family.update!(currency: "PLN")
  end

  test "the family's own, then those of late operations by count, of accounts and the common ones" do
    add "CZK"
    2.times { add "UAH" }
    @account.update_column(:currency, "CHF")

    assert_equal %w[PLN UAH CZK USD CHF EUR GBP], codes
  end

  test "a currency not used for long is not among them" do
    add "CZK", date: 100.days.ago.to_date

    assert_not_includes codes, "CZK"
  end

  test "accounts the user does not see do not count" do
    stranger = @family.users.create!(email: "stranger@example.com", password: "password123", role: "member")
    AccountShare.where(user: stranger).delete_all
    @account.update_column(:currency, "CHF")
    add "CZK"

    assert_equal %w[PLN USD EUR GBP], Family::FrequentCurrencies.new(@family, user: stranger).codes
  end

  private
    def codes = Family::FrequentCurrencies.new(@family, user: @user).codes

    def add(currency, date: Date.current)
      @account.entries.create!(name: "x", date: date, amount: 1, currency: currency, entryable: Transaction.new)
    end
end
