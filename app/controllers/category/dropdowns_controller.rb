class Category::DropdownsController < ApplicationController
  before_action :set_from_params

  def show
    @categories = categories_scope.to_a.excluding(@selected_category).prepend(@selected_category).compact
    @recent_categories = Category.recently_used_for(family: Current.family, excluding: @selected_category).to_a

    @nature = @transaction.entry.amount.negative? ? "inflow" : "outflow"
    @category_groups, @other_side_groups = Category::Sides.new(Current.family).split(Category::Group.for(@categories), @nature)
  end

  private
    def set_from_params
      if params[:category_id]
        @selected_category = categories_scope.find(params[:category_id])
      end

      if params[:transaction_id]
        @transaction = Current.family.transactions
          .joins(entry: :account)
          .merge(Account.accessible_by(Current.user))
          .find(params[:transaction_id])
      end
    end

    def categories_scope
      Current.family.categories.alphabetically
    end
end
