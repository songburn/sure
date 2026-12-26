require "test_helper"

class TransactionCategoriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:family_admin)
    @entry = entries(:transaction)
    @transaction = transactions(:one)
  end

  test "changing the category runs rules set to apply immediately" do
    @entry.account.family.rules.create!(
      name: "Immediate", resource_type: "transaction", active: true, apply_immediately: true,
      actions: [ Rule::Action.new(action_type: "exclude_transaction") ]
    )

    patch transaction_category_url(@entry),
      params: { entry: { entryable_type: "Transaction", entryable_attributes: { id: @transaction.id, category_id: categories(:income).id } } },
      as: :turbo_stream

    assert_enqueued_with(job: ApplyImmediateRulesJob, args: [ @entry.account.family, { transaction_ids: [ @transaction.id ] } ])
  end

  test "assigning a category touches its last_used_at" do
    category = categories(:income)
    assert_nil category.last_used_at

    patch transaction_category_url(@entry),
      params: { entry: { entryable_type: "Transaction", entryable_attributes: { id: @transaction.id, category_id: category.id } } },
      as: :turbo_stream

    assert_not_nil category.reload.last_used_at
  end

  test "clearing a category does not touch any category's last_used_at" do
    category = @transaction.category
    assert_nil category.last_used_at

    patch transaction_category_url(@entry),
      params: { entry: { entryable_type: "Transaction", entryable_attributes: { id: @transaction.id, category_id: nil } } },
      as: :turbo_stream

    assert_response :success
    assert_nil @transaction.reload.category_id
    assert_nil category.reload.last_used_at
  end

  test "remembers the shop's category without a word" do
    @entry.update!(name: "Zabka Z6845 k.2")

    pick categories(:income)

    assert_equal "Zabka", @entry.account.family.rules.ordered.last.name
    assert_not_includes response.body, %(target="cta")
  end

  test "asks how far the category reaches when other operations would change" do
    learned_shop_with_a_filled_payment

    assert_no_difference -> { @entry.account.family.rules.count } do
      pick categories(:income)
    end

    assert_match %(target="cta"), response.body
    assert_match transaction_category_rule_path(@entry), response.body
    assert_match "Zabka: always “Income”?", CGI.unescapeHTML(response.body)
  end

  test "remembers nothing when the person switched it off" do
    users(:family_admin).update!(rule_prompts_disabled: true)
    @entry.update!(name: "Zabka Z6845 k.2")

    assert_no_difference("Rule.count") { pick categories(:income) }
  end

  test "guests teach no rules" do
    @entry.update!(name: "Zabka Z6845 k.2")
    @entry.account.update!(owner: family_guest)
    sign_in family_guest

    assert_no_difference("Rule.count") { pick categories(:income) }
    assert_equal categories(:income).id, @transaction.reload.category_id
  end

  test "a rule that cannot be written does not take the category away" do
    @entry.update!(name: "Zabka Z6845 k.2")
    Rule.any_instance.stubs(:save!).raises(ActiveRecord::RecordInvalid)

    pick categories(:income)

    assert_response :success
    assert_equal categories(:income).id, @transaction.reload.category_id
  end

  test "a matched transfer's inflow leg does not take a category" do
    outflow, inflow = create_contribution_transfer
    category = categories(:income)

    patch transaction_category_url(inflow.entry),
          params: { entry: { entryable_type: "Transaction", entryable_attributes: { id: inflow.id, category_id: category.id } } },
          as: :turbo_stream

    assert_response :unprocessable_entity
    assert_nil inflow.reload.category_id
    assert_nil outflow.reload.category_id
  end

  test "a matched transfer's outflow leg still takes a category" do
    outflow, _inflow = create_contribution_transfer
    category = categories(:income)

    patch transaction_category_url(outflow.entry),
          params: { entry: { entryable_type: "Transaction", entryable_attributes: { id: outflow.id, category_id: category.id } } },
          as: :turbo_stream

    assert_response :success
    assert_equal category, outflow.reload.category
  end

  private
    def pick(category)
      patch transaction_category_url(@entry),
        params: { entry: { entryable_type: "Transaction", entryable_attributes: { id: @transaction.id, category_id: category.id } } },
        as: :turbo_stream
    end

    def learned_shop_with_a_filled_payment
      @entry.update!(name: "Zabka Z6845 k.2")
      @entry.account.family.rules.create!(name: "Zabka", resource_type: "transaction", active: true,
        conditions: [ Rule::Condition.new(condition_type: "transaction_name", operator: "starts_with", value: "Zabka") ],
        actions: [ Rule::Action.new(action_type: "set_transaction_category", value: categories(:food_and_drink).id) ])
      @entry.account.entries.create!(name: "Zabka Z1", amount: 5, currency: "USD", date: Date.current,
        entryable: Transaction.new(category: categories(:food_and_drink)))
    end

    def create_contribution_transfer
      outflow = Transaction.create!(kind: "investment_contribution")
      Entry.create!(account: accounts(:depository), entryable: outflow, name: "Contribution", amount: 500, currency: "USD", date: Date.current)
      inflow = Transaction.create!(kind: "funds_movement")
      Entry.create!(account: accounts(:investment), entryable: inflow, name: "Contribution", amount: -500, currency: "USD", date: Date.current)
      Transfer.create!(inflow_transaction: inflow, outflow_transaction: outflow, status: "confirmed")
      [ outflow, inflow ]
    end
end
