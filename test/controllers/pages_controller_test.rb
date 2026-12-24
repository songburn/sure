require "test_helper"

class PagesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @intro_user = users(:intro_user)
    @family = @user.family
  end


  test "the app opens on the operations and carries the message along" do
    get intro_path
    follow_redirect!
    assert_redirected_to transactions_path

    follow_redirect!
    assert_response :ok
    assert_select "[data-controller='element-removal']", text: /Intro is only available to guest users/
  end

  test "the app opens a guest with the intro layout on the chats" do
    sign_in @intro_user

    get root_path

    assert_redirected_to chats_path
  end

  test "inactive user's existing session is revoked" do
    session_record = @user.sessions.order(:created_at).last
    @user.update_column(:active, false)

    get root_path

    assert_redirected_to new_session_path
    assert_not Session.exists?(session_record.id)
  end

  test "update_preferences persists dashboard section layout height" do
    patch "/dashboard/preferences", params: {
      preferences: { dashboard_section_layout: { net_worth_chart: { height: "compact" } } }
    }, as: :json

    assert_response :ok
    assert_equal "compact", @user.reload.dashboard_section_height("net_worth_chart")
  end

  test "update_preferences saves the preview Sankey grouping and ignores unknown ones" do
    patch "/dashboard/preferences", params: { preferences: { cashflow_sankey_group_by: "account" } }, as: :json
    assert_response :success
    assert_equal "account", @user.reload.cashflow_sankey_group_by

    patch "/dashboard/preferences", params: { preferences: { cashflow_sankey_group_by: "merchant" } }, as: :json
    assert_equal "account", @user.reload.cashflow_sankey_group_by
  end

  test "update_preferences persists dashboard section width" do
    patch "/dashboard/preferences", params: {
      preferences: { dashboard_section_layout: { cashflow_sankey: { col_span: "single" } } }
    }, as: :json

    assert_response :ok
    assert_equal "single", @user.reload.dashboard_section_width("cashflow_sankey")
  end

  # A user who never reordered has only the default order saved, which leaves
  # out widgets like money_flow that render after it.
  test "update_preferences keeps a hidden widget's place when the saved order never listed it" do
    @user.update_dashboard_section_hidden("money_flow", true)

    patch "/dashboard/preferences", params: {
      preferences: { section_order: %w[cashflow_sankey outflows_donut net_worth_chart balance_sheet spending_trend investment_summary] }
    }, as: :json

    assert_response :ok
    assert_equal %w[cashflow_sankey outflows_donut net_worth_chart balance_sheet money_flow spending_trend investment_summary],
      @user.reload.dashboard_section_order
  end

  test "update_section_hidden hides and re-adds a section" do
    patch dashboard_section_hidden_path("net_worth_chart"), params: { hidden: true }

    assert_redirected_to root_path(customize: true, hidden_section: "net_worth_chart")
    assert_equal %w[net_worth_chart], @user.reload.dashboard_hidden_sections

    patch dashboard_section_hidden_path("net_worth_chart"), params: { hidden: false }

    assert_redirected_to root_path(customize: true, shown_section: "net_worth_chart")

    assert_equal [], @user.reload.dashboard_hidden_sections
  end

  test "update_section_hidden keeps the dashboard's view params and focuses the changed widget" do
    view_params = {
      start_date: "2026-08-01", end_date: "2026-08-31",
      money_flow_month: "2026-07-01", money_flow_account_ids: [ accounts(:depository).id ],
      spending_month: "2026-06-01", spending_category_ids: [ categories(:food_and_drink).id ]
    }

    patch dashboard_section_hidden_path("net_worth_chart"), params: view_params.merge(hidden: true)

    assert_redirected_to root_path(view_params.merge(customize: true, hidden_section: "net_worth_chart"))
  end

  test "update_section_hidden rejects unknown sections" do
    patch dashboard_section_hidden_path("not_a_widget"), params: { hidden: true }

    assert_response :not_found
    assert_equal [], @user.reload.dashboard_hidden_sections
  end

  test "update_preferences ignores malformed dashboard_section_layout without erroring" do
    assert_no_changes -> { @user.reload.dashboard_section_height("net_worth_chart") } do
      patch "/dashboard/preferences", params: {
        preferences: { dashboard_section_layout: "not-a-hash" }
      }, as: :json
    end

    assert_response :ok
  end

  test "intro page requires guest role" do
    get intro_path

    assert_redirected_to root_path
    assert_equal "Intro is only available to guest users.", flash[:alert]
  end

  test "intro page is accessible for guest users" do
    sign_in @intro_user

    get intro_path

    assert_response :ok
  end

  test "a page mounts the release highlight when the deployed release is unseen" do
    @user.update!(preferences: {})

    get transactions_path

    assert_response :ok
    assert_select "[data-controller='release-highlight'][data-release-highlight-tag-value=?]", Sure.version.to_release_tag
  end

  test "a page omits the release highlight once the deployed release was seen" do
    @user.mark_release_seen!(Sure.version.to_release_tag)

    get transactions_path

    assert_response :ok
    assert_select "[data-controller='release-highlight']", count: 0
  end

  test "changelog" do
    VCR.use_cassette("git_repository_provider/fetch_latest_release_notes") do
      get changelog_path
      assert_response :ok
      assert_select "[data-breadcrumbs]", text: /What's new/
    end
  end

  test "changelog with nil release notes" do
    # Mock the GitHub provider to return nil (simulating API failure or no releases)
    github_provider = mock
    github_provider.expects(:fetch_latest_release_notes).returns(nil)
    Provider::Registry.stubs(:get_provider).with(:github).returns(github_provider)

    get changelog_path
    assert_response :ok
    assert_select "h2", text: "Release notes unavailable"
    assert_select "a[href='https://github.com/we-promise/sure/releases']"
  end

  test "changelog with incomplete release notes" do
    # Mock the GitHub provider to return incomplete data (missing some fields)
    github_provider = mock
    incomplete_data = {
      avatar: nil,
      username: "maybe-finance",
      name: "Test Release",
      published_at: nil,
      body: nil
    }
    github_provider.expects(:fetch_latest_release_notes).returns(incomplete_data)
    Provider::Registry.stubs(:get_provider).with(:github).returns(github_provider)

    get changelog_path
    assert_response :ok
    assert_select "h2", text: "Test Release"
    # Should not crash even with nil values
  end

  test "feedback" do
    get feedback_path
    assert_response :ok
    assert_select "[data-breadcrumbs]", text: /Feedback/
  end

  test "update_preferences persists the Sankey comparison opt-in" do
    patch "/dashboard/preferences", params: { preferences: { cashflow_preview_enabled: true } }, as: :json
    assert_response :ok
    assert_equal true, @user.reload.cashflow_preview_enabled?

    patch "/dashboard/preferences", params: { preferences: { cashflow_preview_enabled: false } }, as: :json
    assert_response :ok
    assert_equal false, @user.reload.cashflow_preview_enabled?
  end

  test "an html Sankey comparison toggle redirects back to the dashboard" do
    patch "/dashboard/preferences",
      params: { preferences: { cashflow_preview_enabled: "1" } },
      headers: { "HTTP_REFERER" => root_url(period: "last_30_days") }

    assert_redirected_to root_url(period: "last_30_days")
    assert_equal true, @user.reload.cashflow_preview_enabled?

    patch "/dashboard/preferences",
      params: { preferences: { cashflow_preview_enabled: "0" } },
      headers: { "HTTP_REFERER" => root_url(period: "last_30_days") }

    assert_redirected_to root_url(period: "last_30_days")
    assert_equal false, @user.reload.cashflow_preview_enabled?
  end
end
