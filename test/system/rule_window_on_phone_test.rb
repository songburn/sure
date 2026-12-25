require "application_system_test_case"
require "support/phone_browser"

# The window of a rule is a form of rows; one that does not wrap widens the whole window past the screen.
class RuleWindowOnPhoneTest < ApplicationSystemTestCase
  include PhoneBrowser

  WINDOW = "turbo-frame#modal dialog[open]".freeze

  setup do
    skip "needs Chrome DevTools" unless devtools?

    @user = users(:family_admin)
    start_phone user_agent: IPHONE
  end

  teardown do
    stop_phone if devtools?
  end

  test "it keeps within the screen, whatever is added to the rule" do
    # Russian labels are the longest of those the family uses.
    @user.update!(locale: "ru")
    sign_in @user
    visit transactions_path
    path = new_rule_path(resource_type: "transaction", name: "Bistro", action_type: "set_transaction_category", action_value: categories(:food_and_drink).id)
    execute_script("document.querySelector('turbo-frame#modal').src = arguments[0]", path)

    within WINDOW do
      assert_within_screen

      find("[data-action='rules#addConditionGroup']").click
      find("[data-action='rule--conditions#addSubCondition']").click
      assert_within_screen

      find("[data-action='rules#addAction']").click
      all("select[name$='[action_type]']").last.find("option[value='split_transaction']").select_option
      assert_selector "[data-controller='rule--split-action']"
      assert_within_screen
    end
  end

  private
    def assert_within_screen
      left, right, visible, needed = evaluate_script(<<~JS)
        (() => {
          const panel = document.querySelector("#{WINDOW} [data-DS--dialog-target='content']");
          const { left, right } = panel.getBoundingClientRect();
          const { clientWidth, scrollWidth } = panel.firstElementChild;
          return [left, innerWidth - right, clientWidth, scrollWidth];
        })()
      JS
      assert_equal [ 12, 12 ], [ left, right ], "the window should keep its margins"
      assert_equal visible, needed, "the window should not scroll sideways"
    end
end
