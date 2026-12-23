require "test_helper"

class PortfolioCurrencyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:family_admin)
    @family = @user.family
  end

  test "offers the family's currency first, then zloty, euro and dollar" do
    assert_equal %w[USD PLN EUR], PortfolioCurrency.options(@family)
  end

  test "remembers a pick and brings its rates" do
    assert_nil PortfolioCurrency.chosen_by(@user)

    assert_enqueued_with(job: PortfolioCurrencyRatesJob, args: [ @family ]) { PortfolioCurrency.choose(@user, "EUR") }
    assert_equal "EUR", PortfolioCurrency.chosen_by(@user.reload)
    assert_no_enqueued_jobs { PortfolioCurrency.choose(@user, "EUR") }
  end

  test "ignores a currency that is not offered" do
    PortfolioCurrency.choose(@user, "XYZ")

    assert_nil PortfolioCurrency.chosen_by(@user.reload)
  end

  test "asks for rates only from the currencies investments are kept in, from their first operation" do
    assert_empty PortfolioCurrency.rate_pairs

    PortfolioCurrency.choose(@user, "EUR")
    first = @family.accounts.where(accountable_type: %w[Investment Crypto]).joins(:entries).minimum("entries.date")

    assert_equal({ %w[USD EUR] => first }, PortfolioCurrency.rate_pairs)
    assert_includes MarketDataImporter.new.required_exchange_rate_pairs, { source: "USD", target: "EUR", start_date: first }
  end
end
