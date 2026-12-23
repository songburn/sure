require "application_system_test_case"

# A phone opens the suggestions of the name field in a dialog with a field of its own.
class TypedNameKeptTest < ApplicationSystemTestCase
  setup do
    sign_in users(:family_admin)
    page.current_window.resize_to(390, 844)
    visit new_transaction_url(account_id: accounts(:depository).id)
    # The answer never comes, as on a slow network.
    page.execute_script(<<~JS)
      const send = window.fetch;
      window.fetch = (url, init) => String(url).includes("name_suggestions") ? new Promise(() => {}) : send(url, init);
    JS
    find("#entry_name").click
  end

  teardown { page.current_window.resize_to(1400, 1400) }

  test "a name entered before the suggestions arrive stays and is saved" do
    find("dialog.hw-combobox__dialog[open] input[role='combobox']").send_keys("Кофе", :enter)

    assert_no_selector "dialog.hw-combobox__dialog[open]"
    assert_field "entry_name", with: "Кофе"

    fill_in "entry_amount", with: "12"
    click_on "Add transaction"
    assert_no_selector "#entry_name"
    assert_equal 12, accounts(:depository).entries.find_by!(name: "Кофе").amount
  end

  test "an emptied name stays empty" do
    find("dialog.hw-combobox__dialog[open] input[role='combobox']").send_keys("Кo", :backspace, :backspace, :enter)

    assert_no_selector "dialog.hw-combobox__dialog[open]"
    assert_field "entry_name", with: ""
  end
end
