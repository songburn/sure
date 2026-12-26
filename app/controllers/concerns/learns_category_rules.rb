# A category picked by hand becomes the rule of its shop (Rule::ShopCategory), without a word. A
# question is asked only when other operations of that shop would change with it.
module LearnsCategoryRules
  extend ActiveSupport::Concern

  private
    # Call it right after the save: it reads what the save changed.
    def learn_category_rule(transaction)
      return if Current.user.guest? || Current.user.rule_prompts_disabled
      return unless transaction.saved_change_to_category_id?

      shop = Rule::ShopCategory.new(transaction)
      return unless shop.learn! == :ask

      flash[:cta] = {
        type: "category_rule",
        entry_id: transaction.entry.id,
        shop_name: shop.name,
        category_name: transaction.category.display_name,
        others_count: shop.others_count
      }
    rescue ActiveRecord::ActiveRecordError => e
      # The category is saved already; a rule that fails must not take that away.
      Rails.logger.error("No rule learned from transaction #{transaction.id}: #{e.class}: #{e.message}")
    end
end
