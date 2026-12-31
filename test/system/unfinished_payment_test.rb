require "application_system_test_case"
require "support/phone_browser"

# A BLIK payment the bank told of without its amount, on a phone.
class UnfinishedPaymentTest < ApplicationSystemTestCase
  include PhoneBrowser

  setup do
    skip "needs Chrome DevTools" unless devtools?

    @user = users(:family_admin)
    @user.update!(default_account: accounts(:depository))
    @blik = PhoneMessage.create!(
      user: @user, source: "bank", status: "blik", created_at: 1.day.ago,
      content: { "app" => "Millennium", "body" => "Potwierdź transakcję BLIK" }
    )
    start_phone user_agent: IPHONE
    cdp "Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ]
    sign_in @user
    visit transactions_path
  end

  teardown do
    if devtools?
      cdp "Emulation.setEmulatedMedia", features: []
      stop_phone
    end
  end

  test "a tap opens the form with its day, and the operation takes its place" do
    find("[data-unfinished] a").click
    assert_equal "entry_amount", page.evaluate_script("document.activeElement.id")
    assert_equal 1.day.ago.to_date.iso8601, find("#phone_entry_date", visible: :all).value

    page.send_keys "23.5"
    find("[form='phone_entry_form']").click
    assert_no_selector "#phone_entry_form"
    assert_no_selector "[data-unfinished]"
    assert_no_selector "[data-pending-entry]"

    assert_equal [ 23.5, 1.day.ago.to_date ], [ @blik.reload.entry.amount, @blik.entry.date ]
    assert_no_selector "[data-testid='unfinished']"
  end

  test "closed without an amount, it goes on waiting" do
    find("[data-unfinished] a").click
    within("dialog[open]") { find("[data-action='phone-entry#close']").click }
    assert_selector "[data-unfinished]"

    find("[data-testid='phone-entry']").click
    assert_no_selector "dialog[open] [name='phone_message_id']", visible: :all
    assert_equal Date.current.iso8601, find("#phone_entry_date", visible: :all).value
  end

  test "is deleted after a question" do
    find("[data-unfinished] button").click
    within("#confirm-dialog") { click_on "Delete" }

    assert_no_selector "[data-unfinished]"
    assert_no_selector "[data-testid='unfinished']"
    wait_until { @blik.reload.settled_at }
    assert_nil @blik.entry
  end

  private
    def wait_until(&condition)
      Timeout.timeout(Capybara.default_max_wait_time) { sleep 0.05 until condition.call }
    end
end
