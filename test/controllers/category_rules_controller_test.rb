require "test_helper"

class CategoryRulesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
    @family.rules.destroy_all
    @groceries, @cafe = categories(:food_and_drink), categories(:income)
    @rule = @family.rules.create!(name: "Zabka", resource_type: "transaction", active: true,
      conditions: [ Rule::Condition.new(condition_type: "transaction_name", operator: "starts_with", value: "Zabka") ],
      actions: [ Rule::Action.new(action_type: "set_transaction_category", value: @groceries.id) ])
    @past = pay(@groceries)
    @entry = pay(@cafe)
  end

  test "only this one clears the question and settles the shop" do
    answer "this"

    assert_response :success
    assert_match %r{<turbo-stream action="replace" target="cta"><template><div id="cta"></div>}, response.body
    assert @rule.reload.category_settled?
    assert_equal @groceries.id, @rule.actions.sole.value
  end

  test "all new ones changes the rule alone" do
    answer "new"

    assert_equal @cafe.id, @rule.actions.sole.reload.value
    assert_equal @groceries, @past.transaction.reload.category
  end

  test "past ones too draws the page again" do
    answer "all"

    assert_match "redirect", response.body
    assert_equal @cafe, @past.transaction.reload.category
  end

  test "an unknown answer is refused" do
    answer "whatever"

    assert_response :unprocessable_entity
    assert_equal @groceries.id, @rule.actions.sole.reload.value
  end

  test "guests change no rules" do
    sign_in family_guest
    answer "new"

    assert_equal @groceries.id, @rule.actions.sole.reload.value
  end

  test "operations of another family are not found" do
    sign_in users(:empty)
    answer "new"

    assert_response :not_found
  end

  private
    def pay(category)
      accounts(:depository).entries.create!(name: "Zabka", amount: 5, currency: "USD", date: Date.current, entryable: Transaction.new(category: category))
    end

    def answer(reach)
      post transaction_category_rule_url(@entry), params: { reach: reach }, as: :turbo_stream
    end
end
