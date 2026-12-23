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

  test "a box on the map opens the category's transactions" do
    find("[data-testid='categories-map'] a", text: "Mapped Coffee").click

    assert_current_path(/\/transactions\?/)
    assert_includes URI.decode_www_form_component(current_url), "Mapped Coffee"
  end
end
