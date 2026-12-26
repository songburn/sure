# The switch used to silence the «create a rule?» prompt; now it decides whether the categories of
# shops are remembered. Whoever silenced the prompt did not turn that down, so it starts on for all.
class RememberShopCategoriesForEveryone < ActiveRecord::Migration[8.1]
  def up
    execute "UPDATE users SET rule_prompts_disabled = FALSE WHERE rule_prompts_disabled"
  end

  def down
    # Who had silenced the prompt is not kept.
  end
end
