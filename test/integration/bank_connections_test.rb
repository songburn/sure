require "test_helper"

class BankConnectionsTest < ActionDispatch::IntegrationTest
  BANK_CONTROLLERS = %r{\A(\w+_items(/\w+)?|settings/providers)\z}

  test "on unless told otherwise" do
    with_env_overrides(BANK_CONNECTIONS_ENABLED: nil) { assert BankConnections.enabled? }
    with_env_overrides(BANK_CONNECTIONS_ENABLED: "") { assert BankConnections.enabled? }
    switched_off { assert_not BankConnections.enabled? }
  end

  test "the closed addresses are those of the bank connections and no others" do
    plaid = { controller: "webhooks", action: /\Aplaid/ }

    Rails.application.routes.routes.each do |route|
      next if route.defaults[:controller].blank?

      path = route.path.spec.to_s.delete_suffix("(.:format)")
      bank = route.defaults[:controller].match?(BANK_CONTROLLERS) ||
        (route.defaults[:controller] == plaid[:controller] && route.defaults[:action].match?(plaid[:action]))

      assert_equal bank, path.match?(BankConnections::PATHS), "#{route.defaults[:controller]}##{route.defaults[:action]} at #{path}"
    end
  end

  test "switched off, the addresses do not exist" do
    sign_in users(:family_admin)

    switched_off do
      get settings_providers_path
      assert_response :not_found
      get "/settings/bank_sync"
      assert_response :not_found
      get new_mercury_item_path
      assert_response :not_found
      assert_no_difference("MercuryItem.count") { post mercury_items_path, params: { mercury_item: { name: "Bank", token: "token" } } }
      assert_response :not_found
      post webhooks_plaid_path
      assert_response :not_found

      get settings_preferences_path
      assert_response :success
      assert_select "a[href=?]", settings_providers_path, count: 0
    end
  end

  test "switched on, the page of providers is there" do
    sign_in users(:family_admin)

    get settings_preferences_path
    assert_select "a[href=?]", settings_providers_path
    get settings_providers_path
    assert_response :success
  end

  test "switched off, a new account starts with its form" do
    sign_in users(:family_admin)

    get new_depository_path(step: "method_select")
    assert_select "form[action=?]", depositories_path, count: 0

    switched_off do
      %w[depository credit_card investment crypto loan].each do |type|
        get public_send("new_#{type}_path", step: "method_select")
        assert_select "form[action=?]", public_send("#{type.pluralize}_path")
      end

      get accounts_path
      assert_response :success
      assert_select "a[href$=select_provider]", count: 0
    end
  end

  test "switched off, only accounts kept by hand are synced" do
    family = families(:dylan_family)
    sync = family.syncs.create!
    Account.any_instance.expects(:sync_later).times(family.accounts.manual.count)
    PlaidItem.any_instance.expects(:sync_later).never
    MercuryItem.any_instance.expects(:sync_later).never

    switched_off { Family::Syncer.new(family).perform_sync(sync) }
  end

  test "switched off, the scheduled bank jobs do nothing" do
    SyncSchedule.expects(:due).never
    CoinstatsItem.expects(:active).never

    switched_off do
      SyncScheduledItemsJob.perform_now
      SyncHourlyJob.perform_now
      assert_no_enqueued_jobs(only: PlaidTransactionsRefreshAllJob) do
        families(:dylan_family).request_plaid_transactions_refreshes_later(source: "test")
      end
    end
  end

  private
    def switched_off(&block)
      with_env_overrides(BANK_CONNECTIONS_ENABLED: "false", &block)
    end
end
