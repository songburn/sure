require "application_system_test_case"

class ReportsCategoriesTest < ApplicationSystemTestCase
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @category = @user.family.categories.create!(name: "Mapped Coffee")
    create_transaction(account: accounts(:depository), date: Date.current, amount: 4000, category: @category)

    sign_in @user
    visit reports_path(period_type: :monthly)
  end

  test "the section opens as a map and remembers the list once chosen" do
    within "section[data-section-key='transactions_breakdown']" do
      assert_selector "[data-testid='categories-map'] a", text: "Mapped Coffee"
      assert_no_selector "table"

      click_button I18n.t("reports.compact.views.list")
      assert_selector "table a", text: "Mapped Coffee"
      assert_no_selector "[data-testid='categories-map']"
    end

    visit reports_path(period_type: :monthly)

    within "section[data-section-key='transactions_breakdown']" do
      assert_selector "table a", text: "Mapped Coffee"
      assert_selector "button[aria-pressed='true']", text: I18n.t("reports.compact.views.list")
    end
  end

  test "the choice of the view is on the title row and leaves the section open" do
    section = find("section[data-section-key='transactions_breakdown']")
    within section do
      within("summary", match: :first) { click_button I18n.t("reports.compact.views.list") }
      assert_selector "details[open] table a", text: "Mapped Coffee"

      find("h2").click
      assert_no_selector "details[open] > summary h2"
      assert_no_button I18n.t("reports.compact.views.map")
    end
  end

  test "a tap on the percentage explains it" do
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
    (1..14).each { |month| create_transaction(account: accounts(:depository), date: Date.current - month.months, amount: 100, category: @category) }
    visit reports_path(period_type: :last_6_months)

    within "[data-testid='normal-change']" do
      assert_no_text "more than normal"
      find("button").click
      assert_text(/\d+% more than normal/)
    end
    find("[data-testid='report-summary']").click
    assert_no_text "more than normal"
  end

  test "a box on the map opens the category's transactions" do
    find("[data-testid='categories-map'] a", text: "Mapped Coffee").click

    assert_current_path(/\/transactions\?/)
    assert_includes URI.decode_www_form_component(current_url), "Mapped Coffee"
  end
end
