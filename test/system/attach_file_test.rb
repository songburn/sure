require "application_system_test_case"

# One button under «More» chooses a file and sends it at once.
class AttachFileTest < ApplicationSystemTestCase
  setup do
    sign_in @user = users(:family_admin)
    @entry = accounts(:depository).entries.create!(date: Date.current, amount: 12, currency: "USD", name: "Cinema", entryable: Transaction.new)
    visit transactions_url
    find("a[href='#{entry_path(@entry)}']", match: :first).click
    find("dialog[open] summary", text: /\A#{I18n.t("phone_entries.more")}\z/i).click
  end

  test "a chosen file is sent at once and stands in the list, and is deleted from there" do
    within("[data-testid=attachments]") do
      assert_button I18n.t("transactions.attachments.attach")
      choose_file file_fixture("profile_image.png")

      assert_link "profile_image.png"
      assert_button I18n.t("transactions.attachments.attach")
    end
    assert_equal 1, @entry.entryable.attachments.count

    within("[data-testid=attachments]") { find("button[aria-label='#{I18n.t("transactions.attachments.delete")}']").click }
    within("#confirm-dialog") { find("button[value=confirm]").click }
    within("[data-testid=attachments]") { assert_no_link "profile_image.png" }
    assert_equal 0, @entry.entryable.attachments.count
  end

  test "a file that is too large is refused before it is sent" do
    page.execute_script("document.querySelector('[data-controller=attachment-picker]').dataset.attachmentPickerMaxSizeValue = 10")

    within("[data-testid=attachments]") do
      choose_file file_fixture("profile_image.png")

      assert_text I18n.t("transactions.attachments.too_large", size: 10)
      assert_button I18n.t("transactions.attachments.attach")
    end
    assert_equal 0, @entry.entryable.attachments.count
  end

  private
    def choose_file(path)
      attach_file "attachments[]", path, make_visible: true
    end
end
