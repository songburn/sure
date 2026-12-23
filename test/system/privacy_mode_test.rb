require "application_system_test_case"

class PrivacyModeTest < ApplicationSystemTestCase
  include EntriesTestHelper

  setup do
    @user = users(:family_admin)
    @category = @user.family.categories.create!(name: "Private Coffee")
    @entry = create_transaction(account: accounts(:depository), name: "Flat white", date: Date.current, amount: 16, category: @category)
    sign_in @user
  end

  test "balances turn into dots of one width and the chart keeps its line" do
    turn_on_privacy_mode

    assert_selector "#netWorthChart svg path", visible: :all
    totals = page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll("#balance-sheet p.privacy-sensitive:not(.privacy-open)"))
        .filter((element) => element.offsetParent)
        .map((element) => {
          const range = document.createRange();
          range.selectNodeContents(element);
          return [ element.textContent.trim().length, range.getBoundingClientRect().width, getComputedStyle(element, "::after").content ];
        })
    JS

    assert_operator totals.size, :>, 1
    totals.each do |length, width, dots|
      assert_operator length, :>, 1
      assert_equal 0, width.round, "a hidden amount still takes room"
      assert_equal '"••••"', dots
    end
  end

  test "operations stay readable while the month's totals are hidden" do
    turn_on_privacy_mode
    visit transactions_path

    assert_equal "none", dots_of("##{dom_id(@entry)} p.privacy-sensitive")
    assert_equal '"••••••"', dots_of("#total-income")
    assert_equal '"••••••"', dots_of("#total-expense")
  end

  test "spending by category stays readable and income is hidden" do
    create_transaction(account: accounts(:depository), date: Date.current, amount: -5000, category: categories(:income))
    turn_on_privacy_mode
    visit reports_path(period_type: :monthly)
    click_button I18n.t("reports.compact.views.list")

    row = "[data-category='category-%s'] td span.privacy-sensitive"
    assert_equal "none", dots_of(row % @category.id)
    assert_equal '"••••"', dots_of(row % categories(:income).id)
  end

  private

    def turn_on_privacy_mode
      find("[data-privacy-mode-target='toggle']", match: :first).click
      assert_selector "html.privacy-mode"
    end

    def dots_of(selector)
      element = find(selector, match: :first)
      page.evaluate_script("getComputedStyle(arguments[0], '::after').content", element)
    end
end
