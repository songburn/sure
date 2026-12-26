# «Only this operation», answered about a shop: its rule stays as it is, and a category picked by
# hand for one more operation of that shop neither changes the rule nor brings the question back.
class AddCategorySettledToRules < ActiveRecord::Migration[8.1]
  def change
    add_column :rules, :category_settled, :boolean, null: false, default: false
  end
end
