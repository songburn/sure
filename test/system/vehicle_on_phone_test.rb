require "application_system_test_case"
require "support/phone_browser"

class VehicleOnPhoneTest < ApplicationSystemTestCase
  include PhoneBrowser

  setup do
    skip "needs Chrome DevTools" unless devtools?

    @bank = accounts(:depository)
    start_phone(user_agent: IPHONE)
    sign_in users(:family_admin)
  end

  teardown { stop_phone if devtools? }

  test "a vehicle is bought and changed in the window of an operation" do
    visit new_vehicle_path
    fill_in "account[balance]", with: "30000"
    fill_in "account[name]", with: "Van"
    click_on I18n.t("phone_entries.yesterday")
    pick_payer @bank
    click_on I18n.t("phone_entries.submit")
    assert_text "Van"

    van = Account.find_by!(name: "Van")
    assert_equal [ @bank, 1.day.ago.to_date, 30000 ], [ van.vehicle.purchase.paid_from, van.vehicle.purchased_on, van.vehicle.purchase_price.amount ]

    visit edit_vehicle_path(van)
    fill_in "account[accountable_attributes][initial_balance]", with: "28000"
    fill_in "account[accountable_attributes][depreciation_rate]", with: "15"
    click_on I18n.t("vehicles.phone.save")
    wait_until { van.vehicle.reload.depreciation_rate == 15 }

    assert_equal [ 28000, 15 ], [ Account.find(van.id).vehicle.purchase_price.amount, van.vehicle.depreciation_rate ]
  end

  test "the window makes room for the keyboard and closes" do
    visit edit_vehicle_path(accounts(:vehicle))
    settled
    show_keyboard 415
    settled
    assert_operator find_button(I18n.t("vehicles.phone.save")).evaluate_script("this.getBoundingClientRect().bottom"), :<=, 415

    find("button[data-action='phone-entry#close']").click
    assert_no_selector "dialog[open]"
  end

  private
    def pick_payer(account)
      find("#purchase_source_trigger").click
      find("[role=option][data-value='account:#{account.id}']").click
    end
end
