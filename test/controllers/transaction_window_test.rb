require "test_helper"

# The operation window keeps the everyday fields in sight and the rest under "More".
class TransactionWindowTest < ActionDispatch::IntegrationTest
  include EntriesTestHelper

  setup do
    sign_in @user = users(:family_admin)
    @account = accounts(:depository)
    @entry = create_transaction(account: @account, name: "Groceries", amount: 25)
    @more = I18n.t("transactions.window.more")
  end

  test "empty fields wait under more" do
    get transaction_url(@entry)

    assert_response :success
    assert_select sections, text: @more, count: 1
    assert_equal [ false, false, false ], in_sight
  end

  test "filled fields are in sight" do
    @entry.update!(notes: "Seats 41 and 42")
    @entry.transaction.update!(tag_ids: [ tags(:one).id ])
    @entry.transaction.attachments.attach(io: StringIO.new("ticket"), filename: "ticket.pdf", content_type: "application/pdf")

    get transaction_url(@entry)

    assert_equal [ true, true, true ], in_sight
    assert_select "textarea[name='entry[notes]']", count: 1
    assert_select "[data-controller='tag-select']", count: 1
    assert_select "#transaction_attachments_#{@entry.entryable_id}", count: 1
  end

  test "splitting and transfers are left to the list" do
    get transaction_url(@entry)

    assert_select "a[href='#{new_transaction_split_path(@entry)}']", count: 0
    assert_select "a[href='#{new_transaction_transfer_match_path(@entry)}']", count: 0

    get category_dropdown_url(transaction_id: @entry.entryable_id)

    assert_select "a[href='#{new_transaction_split_path(@entry)}']"
    assert_select "a[href='#{new_transaction_transfer_match_path(@entry)}']"
  end

  test "one-time is offered only where it is already on" do
    get transaction_url(@entry)
    assert_select "input[type=checkbox][name='entry[excluded]']", count: 1
    assert_select one_time, count: 0

    @entry.transaction.update!(kind: "one_time")
    get transaction_url(@entry)
    assert_select one_time, count: 1
  end

  test "the account is named only when there are several" do
    get transaction_url(@entry)
    assert_select "select[name='entry[account]']", count: 1

    @user.family.accounts.where.not(id: @account.id).update_all(status: "disabled")
    get transaction_url(@entry)
    assert_select "select[name='entry[account]']", count: 0
  end

  test "deleting stays in the window, except for a part of a split" do
    get transaction_url(@entry)
    assert_select delete_form(@entry), count: 1

    @entry.split!([ { name: "Food", amount: 15, category_id: nil }, { name: "Home", amount: 10, category_id: nil } ])
    part = @entry.child_entries.first
    get transaction_url(part)
    assert_response :success
    assert_select delete_form(part), count: 0
  end

  private
    def sections = "dialog details > summary"
    def one_time = "input[type=checkbox][name='entry[entryable_attributes][kind]']"
    def delete_form(entry) = "form[action='#{entry_path(entry)}'] input[name=_method][value=delete]"

    # Whether tags, notes and files stand outside the "More" section.
    def in_sight
      more = css_select("dialog details").find { |details| details.at_css("> summary").text.strip == @more }

      [ "[data-controller='tag-select']", "textarea[name='entry[notes]']", "#transaction_attachments_#{@entry.entryable_id}" ].map do |selector|
        css_select(selector).first.ancestors.exclude?(more)
      end
    end
end
