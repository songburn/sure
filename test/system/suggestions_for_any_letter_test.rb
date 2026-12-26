require "application_system_test_case"

# The field of a name reached with the keyboard, as on a computer.
class SuggestionsForAnyLetterTest < ApplicationSystemTestCase
  setup { skip "needs Chrome DevTools" unless page.driver.browser.respond_to?(:execute_cdp) }

  test "a Russian name typed without a click brings up the suggestions" do
    user = users(:family_admin)
    user.family.update!(auto_sync_on_login: false)
    accounts(:depository).entries.create!(name: "Кофейня", date: Date.current, amount: 5, currency: "USD", entryable: Transaction.new)
    sign_in user
    visit new_transaction_url(account_id: accounts(:depository).id)

    # With the keys a Russian keyboard reports; WebDriver would name them its own way.
    find("#entry_name").execute_script("this.focus()")
    "Коф".each_char do |letter|
      cdp "Input.dispatchKeyEvent", type: "keyDown", key: letter, text: letter
      cdp "Input.dispatchKeyEvent", type: "keyUp", key: letter
    end
    assert_selector ".hw-combobox [role='option']", text: "Кофейня"
    find("#entry_name").send_keys(:arrow_down, :enter)
    assert_field "entry_name", with: "Кофейня"
    assert_no_selector ".hw-combobox [role='option']"
  end
end
