require "test_helper"

# Reports as a page to read: a short header, the summary in one row, and nothing cut off on a phone.
class ReadableReportsTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    @user = users(:empty)
    @family = @user.family
    @user.update!(onboarded_at: Time.current)
    @account = @family.accounts.create!(name: "Cash", balance: 0, currency: @family.currency, accountable: Depository.new, owner: @user)
    @food = @family.categories.create!(name: "Food", color: "#4da568")
    @cafe = @family.categories.create!(name: "Cafe", color: "#4da568", parent: @food)
    sign_in @user
  end

  test "savings are the balance of the cash accounts, with its change over the period" do
    travel_to Time.zone.local(2026, 12, 10, 12) do
      spend 10, "2026-11-05"
      balances "2026-11-30" => 1000, "2026-12-01" => 1200, "2026-12-10" => 1500

      get reports_path
      assert_equal [ "$1,500", "+50%" ], savings

      get reports_path(period_type: :monthly, start_date: "2026-11-01", end_date: "2026-11-30")
      assert_equal [ "$1,000", nil ], savings

      get reports_path(period_type: :all_time)
      assert_equal [ "$1,500", nil ], savings
    end
  end

  test "a report of a trip has no savings: a balance belongs to no trip" do
    spend 10, Date.current
    get reports_path(filter_tag_ids: [ @family.tags.create!(name: "Trip").id ])
    assert_select "[data-testid=report-summary] [data-testid=summary-figure]", count: 2
  end

  test "the kind of period is one menu that marks the current one" do
    get reports_path(period_type: :quarterly)

    assert_select "[data-testid=report-period-menu] [role=menuitemradio]", count: 7
    assert_select "[data-testid=report-period-menu] [aria-checked=true]", count: 1, text: I18n.t("reports.compact.periods.quarterly")
  end

  test "the tag filter shows only when a tag is applied" do
    tag = @family.tags.create!(name: "Trip")

    get reports_path
    assert_select "input[name='filter_tag_ids[]']", count: 0

    get reports_path(filter_tag_ids: [ tag.id ])
    assert_select "input[type=checkbox][name='filter_tag_ids[]'][checked]", count: 1
  end

  test "an unfinished month is compared with the same days of the month before" do
    travel_to Time.zone.local(2026, 12, 10, 12) do
      spend 100, "2026-11-10"
      spend 900, "2026-11-11"
      spend 150, "2026-12-05"

      get reports_path
      assert_change "+50%"
    end
  end

  test "a finished month is compared with the whole month before, however long" do
    travel_to Time.zone.local(2026, 12, 10, 12) do
      spend 100, "2026-10-01"
      spend 200, "2026-11-30"

      get reports_path(period_type: :monthly, start_date: "2026-11-01", end_date: "2026-11-30")
      assert_change "+100%"
    end
  end

  test "the last day of a long month is compared with the whole shorter one" do
    travel_to Time.zone.local(2026, 3, 31, 12) do
      spend 100, "2026-02-28"
      spend 50, "2026-03-31"

      get reports_path
      assert_change "-50%"
    end
  end

  test "a year so far is compared with the same days of the year before" do
    travel_to Time.zone.local(2026, 6, 10, 12) do
      spend 100, "2025-06-10"
      spend 900, "2025-06-11"
      spend 200, "2026-06-01"

      get reports_path(period_type: :ytd)
      assert_change "+100%"
    end
  end

  test "a single month has no trends section, several months do" do
    spend 10, Date.current

    get reports_path
    assert_select "[data-section-key=trends_insights]", count: 0

    get reports_path(period_type: :last_6_months)
    assert_select "[data-section-key=trends_insights] [data-testid=months-phone] tbody tr", count: 6
    assert_select "[data-testid=months-phone] tfoot th", text: I18n.t("reports.compact.average")
  end

  test "net worth waits for half a year or more" do
    spend 10, Date.current
    get reports_path
    assert_select "[data-section-key=net_worth]", count: 0

    get reports_path(period_type: :quarterly)
    assert_select "[data-section-key=net_worth]", count: 0

    %i[last_6_months last_12_months ytd].each do |type|
      get reports_path(period_type: type)
      assert_select "[data-section-key=net_worth]", count: 1
    end

    get reports_path(period_type: :custom, start_date: "2026-01-01", end_date: "2026-06-30")
    assert_select "[data-section-key=net_worth]", count: 1
  end

  test "net worth says nothing of debts when there are none" do
    spend 10, Date.current
    get reports_path(period_type: :last_6_months)
    assert_select "[data-section-key=net_worth]", text: /#{I18n.t("reports.net_worth.total_liabilities")}/, count: 0

    @family.accounts.create!(name: "Card", balance: 500, currency: @family.currency, accountable: CreditCard.new, owner: @user)
    get reports_path(period_type: :last_6_months)
    assert_select "[data-section-key=net_worth] [data-testid=summary-figure]", text: /#{I18n.t("reports.net_worth.total_liabilities")}/
  end

  test "no preview badges, even with preview features on" do
    @user.update!(preferences: @user.preferences.to_h.merge("preview_features_enabled" => true))

    [ reports_path(period_type: :last_6_months), bills_path, portfolio_path, settings_preferences_path ].each do |path|
      get path
      assert_response :success
      assert_select "main span, nav span", text: /\A\s*#{I18n.t("shared.preview")}\s*\z/, count: 0
      assert_select "[title=?]", I18n.t("shared.preview"), count: 0
    end
  end

  test "on a phone a category opens its subcategories, and each row leads to its operations" do
    spend 30, Date.current, @food
    spend 70, Date.current, @cafe

    get reports_path

    dates = { start_date: Date.current.beginning_of_month, end_date: Date.current.end_of_month }
    assert_select "[data-testid=breakdown-phone] > li", count: 1 do
      assert_select "summary", text: /Food.*100\.00.*100%/m
      assert_select "a[href=?]", transactions_path(q: { categories: [ "Cafe" ], **dates }), text: /Cafe.*70\.00.*70%/m
      assert_select "a[href=?]", transactions_path(q: { categories: [ "Food" ], **dates }), text: I18n.t("reports.compact.all_operations")
    end
  end

  test "a month on its own is in the nominative in Russian" do
    assert_equal "декабрь 2026", I18n.l(Date.new(2026, 12, 1), format: :month_year, locale: :ru)
    assert_equal "март 2026", I18n.l(Date.new(2026, 3, 1), format: :short_month_year, locale: :ru)
    assert_equal "май", I18n.l(Date.new(2026, 5, 1), format: :month_alone, locale: :ru)
    assert_equal "1 декабря 2026", I18n.l(Date.new(2026, 12, 1), format: :long, locale: :ru)
    assert_equal "Dec", I18n.l(Date.new(2026, 12, 1), format: :month_alone, locale: :en)
  end

  private
    def spend(amount, date, category = nil)
      create_transaction(account: @account, amount: amount, date: date, currency: @family.currency, category: category)
    end

    def balances(amounts)
      amounts.each do |date, amount|
        @account.balances.create!(date: date, balance: amount, start_cash_balance: amount, start_non_cash_balance: 0, currency: @family.currency)
      end
    end

    # The amount and the percentage beside its heading.
    def savings
      figure = css_select("[data-testid=report-summary] [data-testid=summary-figure]").find { |node| node.at_css("h3").text == I18n.t("reports.compact.savings") }
      [ figure.at_css("p").text.strip, figure.at_css("span")&.text&.split&.first ]
    end

    def assert_change(percent)
      figure = css_select("[data-testid=summary-figure]").find { |node| node.at_css("h3").text == I18n.t("reports.summary.total_expenses") }
      assert_equal percent, figure.at_css("span").text.split.first
    end
end
