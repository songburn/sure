require "test_helper"

# With a key set, so that what is missing is missing because of the switch.
class AiFeaturesTest < ActionDispatch::IntegrationTest
  AI_CONTROLLERS = %r{\A((api/v1/)?(chats|messages)|chat_reservations|mcp|oauth_(metadata|registration)|bills/ai_reviews|
    settings/(mcp|ai_prompts|llm_usages))\z}x
  AI_ACTIONS = %w[rules#clear_ai_cache admin/system_health#ai_status admin/system_health#verify_worker_ai].freeze
  KEYS = {
    OPENAI_ACCESS_TOKEN: "key", ANTHROPIC_API_KEY: "key", JEV_API_KEY: "key",
    EXTERNAL_ASSISTANT_URL: "https://agent.example.test/v1", EXTERNAL_ASSISTANT_TOKEN: "key"
  }.freeze

  setup do
    @user = users(:family_admin)
    @user.update!(ai_enabled: true)
    @family = @user.family
  end

  test "the closed addresses are those of AI and no others" do
    Rails.application.routes.routes.each do |route|
      next if route.defaults[:controller].blank?

      path = route.path.spec.to_s.gsub(/\(.*?\)/, "")
      action = route.defaults.values_at(:controller, :action).join("#")
      ai = route.defaults[:controller].match?(AI_CONTROLLERS) || AI_ACTIONS.include?(action)

      assert_equal ai, path.match?(AiFeatures.paths), "#{action} at #{path}"
    end
  end

  test "switched off, no provider is built and no feature can run" do
    with_keys do
      assert Provider::Registry.preferred_llm_provider
      assert Provider::Registry.get_provider(:jev)
      assert Assistant::External.configured?
      assert Ai.available?(:chat, family: @family, user: @user)
      assert @user.ai_enabled?
      assert @family.assistant_enabled?
      assert VectorStore::Registry.adapter_name
    end

    switched_off do
      assert_nil Provider::Registry.preferred_llm_provider
      assert_nil Provider::Registry.get_provider(:jev)
      assert_empty Provider::Registry.for_concept(:llm).providers
      assert_not Assistant::External.configured?
      Ai::Routes.features.each { |feature| assert_not Ai.available?(feature, family: @family, user: @user), feature }
      assert_not @user.ai_enabled?
      assert_not @family.assistant_enabled?
      assert_nil VectorStore::Registry.adapter_name
    end
  end

  test "switched off, the addresses do not exist" do
    sign_in @user

    switched_off do
      [ chats_path, new_chat_path, settings_ai_prompts_path, settings_llm_usage_path, settings_mcp_path, "/mcp",
        "/.well-known/oauth-protected-resource", "/.well-known/oauth-authorization-server", "/api/v1/chats" ].each do |path|
        get path
        assert_response :not_found, path
      end
      assert_no_difference("Chat.count") { post chats_path, params: { chat: { content: "Hello" } } }
      assert_response :not_found
      post "/mcp"
      assert_response :not_found
      post "/register"
      assert_response :not_found
    end
  end

  test "switched off, the pages do not mention it" do
    sign_in @user
    @family.rules.create!(resource_type: "transaction", actions: [ Rule::Action.new(action_type: "exclude_transaction") ])

    with_keys do
      get transactions_path
      assert_select "#chat-container"
      assert_select "a[href=?]", chats_path
      get settings_preferences_path
      assert_select "a[href=?]", settings_mcp_path
      get rules_path
      assert_select "form[action=?]", clear_ai_cache_rules_path
    end

    switched_off do
      get transactions_path
      assert_response :success
      assert_select "#chat-container", count: 0
      assert_select "a[href=?]", chats_path, count: 0
      assert_select "[name='q[ai_status][]']", count: 0

      get settings_preferences_path
      assert_select "a[href=?]", settings_classifier_path
      [ settings_mcp_path, settings_ai_prompts_path, settings_llm_usage_path ].each do |path|
        assert_select "a[href=?]", path, count: 0
      end

      get rules_path
      assert_response :success
      assert_select "form[action=?]", clear_ai_cache_rules_path, count: 0

      get new_import_path
      assert_response :success
      assert_select "input[value=DocumentImport]", count: 0
    end
  end

  test "switched off, the settings of the server and its health still open" do
    sign_in users(:sure_support_staff)

    Rails.configuration.stubs(:app_mode).returns("self_hosted".inquiry)
    switched_off do
      get settings_hosting_path
      assert_response :success
      assert_select "[name='setting[openai_access_token]']", count: 0
      get admin_system_health_path(tab: "ai")
      assert_response :success
      assert_select "#ai_status", count: 0
    end
  end

  test "switched off, a guest gets the usual pages in place of the chat" do
    guest = users(:intro_user)
    sign_in guest

    switched_off do
      get root_path
      assert_redirected_to transactions_path
      follow_redirect!
      assert_response :success
      assert_select "a[href=?]", chats_path, count: 0
    end
  end

  private
    def with_keys(&block) = with_env_overrides(KEYS, &block)

    def switched_off(&block) = with_env_overrides(KEYS.merge(AI_ENABLED: "false"), &block)
end
