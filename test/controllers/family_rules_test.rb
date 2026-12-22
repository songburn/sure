require "test_helper"

# New rules act on a payment right away instead of after the next sync
# (family/PLAN.md, feature 3).
class FamilyRulesTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @family = @user.family
    @snacks = @family.categories.create!(name: "Snacks")
    @groceries = @family.categories.create!(name: "Corner shops")
  end

  test "the form for a new rule has apply immediately switched on" do
    get new_rule_url

    assert_response :success
    assert_select "input[type=checkbox][name=?][checked]", "rule[apply_immediately]"
  end

  test "a rule from the categorize wizard applies immediately" do
    assert Rule.create_from_grouping(@family, "Bakery", @snacks).apply_immediately
  end

  test "an imported rule applies immediately, and importing it again keeps the owner's setting" do
    import_rules
    rule = @family.rules.find_by!(name: "Bakeries")
    assert rule.active
    assert rule.apply_immediately

    rule.update!(apply_immediately: false)
    import_rules
    assert_not rule.reload.apply_immediately
  end

  test "an imported rule sorts a phone payment, and a category set by hand stays" do
    @user.update!(default_account: accounts(:depository))
    @family.rules.destroy_all
    import_rules

    quick_entry = QuickEntry.new(user: @user, text: "12,50 zł\nPastry Corner 9")
    perform_enqueued_jobs(only: ApplyImmediateRulesJob) { assert quick_entry.save, quick_entry.errors.full_messages.to_s }
    transaction = quick_entry.entry.transaction
    assert_equal @snacks, transaction.reload.category

    perform_enqueued_jobs(only: ApplyImmediateRulesJob) do
      patch transaction_category_url(quick_entry.entry), params: {
        entry: { entryable_type: "Transaction", entryable_attributes: { id: transaction.id, category_id: @groceries.id } }
      }
    end
    ApplyRulesJob.perform_now(@family)
    assert_equal @groceries, transaction.reload.category
  end

  private
    def import_rules
      conditions = [ { condition_type: "compound", operator: "or", sub_conditions: [
        { condition_type: "transaction_name", operator: "like", value: "Bakery" },
        { condition_type: "transaction_name", operator: "like", value: "Pastry" }
      ] } ]
      csv = CSV.generate do |rows|
        rows << %w[name resource_type active effective_date conditions actions]
        rows << [ "Bakeries", "transaction", "true", "", conditions.to_json,
                  [ { action_type: "set_transaction_category", value: @snacks.name } ].to_json ]
      end
      import = @family.imports.create!(type: "RuleImport", raw_file_str: csv, col_sep: ",")
      import.generate_rows_from_csv
      import.send(:import!)
    end
end
