# The answer to how far a category picked by hand reaches (Rule::ShopCategory#answer!).
class CategoryRulesController < ApplicationController
  include StreamExtensions

  before_action :require_non_guest!

  def create
    entry = Current.accessible_entries.transactions.find(params[:transaction_id])
    return unless require_account_permission!(entry.account, :annotate, redirect_path: transaction_path(entry))

    reach = params[:reach].presence_in(Rule::ShopCategory::REACHES)
    return head(:unprocessable_entity) unless reach

    Rule::ShopCategory.new(entry.transaction).answer!(reach, editable_entries: Current.annotatable_entries)

    respond_to do |format|
      format.html { redirect_back_or_to transactions_path }
      format.turbo_stream do
        # Rows of other operations changed too, so the page is drawn again.
        next stream_redirect_back_or_to(transactions_path) if reach == "all"

        render turbo_stream: turbo_stream.replace("cta", helpers.tag.div(id: "cta"))
      end
    end
  end
end
