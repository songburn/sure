require "test_helper"

class Rule::ShopCategoryTest < ActiveSupport::TestCase
  setup do
    @family = families(:dylan_family)
    @family.rules.destroy_all
    @account = accounts(:depository)
    @groceries = categories(:food_and_drink)
    @cafe = @family.categories.create!(name: "Cafe", color: "#e99537")
  end

  test "a picked category becomes the shop's rule and fills the next payment" do
    assert_nil learn(pay("Zabka Z6845 k.2", @groceries))

    rule = rules.sole
    assert_equal "Zabka", rule.name
    assert rule.active? && rule.apply_immediately?
    assert_equal Date.current, rule.effective_date

    later = pay("Zabka Z4370 k.1")
    refund = pay("Zabka Z4370 k.1", amount: -5)
    run_rules
    assert_equal [ @groceries, @groceries ], [ later.reload.category, refund.reload.category ]
  end

  test "the rule leaves transfers and their fees alone" do
    transfer = Transfer::Creator.new(family: @family, source_account_id: @account.id, destination_account_id: accounts(:credit_card).id,
      date: Date.current, amount: 100, source_fee_amount: 3).create
    fee = transfer.fee_transactions.first
    before = [ transfer.outflow_transaction, transfer.inflow_transaction, fee ].map(&:category)

    learn(pay("Payment", @groceries))
    learn(pay(accounts(:credit_card).name, @groceries))
    run_rules

    assert_equal 2, rules.count
    assert_equal before, [ transfer.outflow_transaction, transfer.inflow_transaction, fee ].map { |leg| leg.reload.category }
  end

  test "another category rewrites the rule when nothing else would change" do
    learn(pay("Zabka Z1", @groceries))
    assert_nil learn(pay("Zabka Z2", @cafe))

    assert_equal @cafe.id, category_id_of(rules.sole)
  end

  test "a category picked by hand elsewhere is safe, so it asks nothing" do
    learn(pay("Zabka Z1", @groceries))
    by_hand = pay("Zabka Z2", @groceries)

    assert_nil learn(pay("Zabka Z3", @cafe))
    run_rules
    assert_equal @groceries, by_hand.reload.category
  end

  test "asks when operations the rule filled would change" do
    payment = contested_payment

    shop = Rule::ShopCategory.new(payment)
    assert_equal :ask, shop.learn!
    assert_equal 1, shop.others_count
    assert_equal @groceries.id, category_id_of(rules.sole)
  end

  test "only this one: the rule stays and never asks about the shop again" do
    answer(contested_payment, "this")

    assert_equal @groceries.id, category_id_of(rules.sole)
    assert_nil learn(pay("Zabka Z9", @cafe))
    assert_equal @groceries.id, category_id_of(rules.sole)
  end

  test "all new ones: past operations keep their category" do
    payment = contested_payment
    answer(payment, "new")
    later = pay("Zabka Z9")
    run_rules

    assert_equal @cafe, later.reload.category
    assert_equal @groceries, @filled.reload.category
  end

  test "past ones too: they change with the rule" do
    answer(contested_payment, "all")

    assert_equal @cafe, @filled.reload.category
    assert_equal @cafe.id, category_id_of(rules.sole)
  end

  test "past ones too: accounts closed to this person are not written to" do
    Rule::ShopCategory.new(contested_payment).answer!("all", editable_entries: @family.entries.none)

    assert_equal @groceries, @filled.reload.category
  end

  test "a broad rule stays, the shop's own goes above its group" do
    broad = broad_rule(%w[Zabka Lidl])
    @family.rules.create!(name: "Below", resource_type: "transaction", actions: [ Rule::Action.new(action_type: "exclude_transaction") ])

    assert_nil learn(pay("Zabka Z1", @cafe))

    own = @family.rules.find_by!(name: "Zabka")
    assert_equal [ own, broad ], rules.ordered.first(2)
    assert_equal broad.effective_date, own.effective_date
    assert_equal @groceries.id, category_id_of(broad.reload)

    zabka, lidl = pay("Zabka Z2"), pay("Lidl")
    run_rules
    assert_equal [ @cafe, @groceries ], [ zabka.reload.category, lidl.reload.category ]
  end

  test "only this one under a broad rule remembers the shop's usual category" do
    broad_rule(%w[Zabka Lidl])
    pay("Zabka Z1")
    run_rules
    payment = pay("Zabka Z2", @cafe)
    assert_equal :ask, learn(payment)

    answer(payment, "this")

    assert_equal @groceries.id, category_id_of(@family.rules.find_by!(name: "Zabka"))
    assert_nil learn(pay("Zabka Z3", @cafe))
  end

  test "a rule that already gives this category is enough" do
    broad_rule(%w[Zabka Lidl])
    learn(pay("Zabka Z1", @groceries))

    assert_equal 1, rules.count
  end

  test "a rule made from the old prompt is rewritten and spares transfers from then on" do
    rule = @family.rules.create!(name: "Zabka", resource_type: "transaction", active: true,
      conditions: [ Rule::Condition.new(condition_type: "transaction_name", operator: "like", value: "Zabka") ],
      actions: [ Rule::Action.new(action_type: "set_transaction_category", value: @groceries.id) ])

    learn(pay("Zabka Z1", @cafe))

    assert_equal rule, rules.sole
    assert_equal @cafe.id, category_id_of(rule.reload)
    assert_equal %w[compound transaction_name], rule.conditions.map(&:condition_type).sort
  end

  test "a shop rule switched off stays off" do
    learn(pay("Zabka Z1", @groceries))
    rules.sole.update!(active: false)

    learn(pay("Zabka Z2", @cafe))

    assert_not rules.sole.active?
    assert_equal @groceries.id, category_id_of(rules.sole)
  end

  test "a shop with a longer name gets a rule of its own above the shorter one" do
    learn(pay("Ikea", @groceries))
    learn(pay("Ikea Restaurant", @cafe))

    assert_equal [ "Ikea Restaurant", "Ikea" ], rules.ordered.map(&:name)
  end

  test "learns nothing from what is not a purchase at a shop" do
    split = pay("Zabka split", @groceries)
    split.entry.split!([ { name: "Zabka part", amount: 4, category_id: @groceries.id }, { name: "Zabka rest", amount: 6, category_id: @cafe.id } ])
    transfer = Transfer::Creator.new(family: @family, source_account_id: @account.id, destination_account_id: accounts(:investment).id,
      date: Date.current, amount: 100, source_fee_amount: 3).create

    [
      pay(@cafe.name, @cafe), pay("#{@cafe.name} - Lidl", @cafe), pay(I18n.t("quick_entries.unnamed", locale: :ru), @cafe),
      pay("VP", @cafe), pay("Zabka old", @cafe, date: 40.days.ago.to_date), pay("Zabka none"),
      split, split.entry.child_entries.first.transaction, transfer.outflow_transaction, transfer.fee_transactions.first
    ].each { |transaction| assert_nil learn(transaction), transaction.entry.name }

    assert_empty rules
  end

  private
    # A category given here is one picked by hand, which the app locks.
    def pay(name, category = nil, amount: 10, date: Date.current)
      @account.entries.create!(name: name, amount: amount, currency: "USD", date: date, entryable: Transaction.new(category: category)).transaction
        .tap { |payment| payment.lock_attr!(:category_id) if category }
    end

    def rules
      Rule.where(family: @family)
    end

    def learn(transaction)
      Rule::ShopCategory.new(Transaction.find(transaction.id)).learn!
    end

    def answer(transaction, reach)
      Rule::ShopCategory.new(Transaction.find(transaction.id)).answer!(reach, editable_entries: @family.entries)
    end

    # The shop has a rule, the rule has filled a payment, and the next one gets another category.
    def contested_payment
      learn(pay("Zabka Z1", @groceries))
      @filled = pay("Zabka Z2")
      run_rules
      pay("Zabka Z3", @cafe)
    end

    def broad_rule(shops)
      any = Rule::Condition.new(condition_type: "compound", operator: "or")
      shops.each { |shop| any.sub_conditions.build(condition_type: "transaction_name", operator: "like", value: shop) }
      @family.rules.create!(name: "Broad", resource_type: "transaction", active: true, effective_date: 4.days.ago.to_date,
        rule_group: @family.rule_groups.create!(name: "Shops"), conditions: [ any ],
        actions: [ Rule::Action.new(action_type: "set_transaction_category", value: @groceries.id) ])
    end

    def run_rules
      Rule::Runner.new(@family, rules: @family.rules.where(active: true), execution_type: "scheduled").run
    end

    def category_id_of(rule)
      rule.actions.reload.find_by!(action_type: "set_transaction_category").value
    end
end
