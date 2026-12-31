class TransactionCategoriesController < ApplicationController
  include ActionView::RecordIdentifier
  include LearnsCategoryRules

  def update
    @entry = Current.accessible_entries.transactions.find(params[:transaction_id])
    return unless require_account_permission!(@entry.account, :annotate, redirect_path: transaction_path(@entry))
    # The inflow leg of a matched transfer shows its outflow's category
    # read-only (Transaction#category_set_on_transfer_outflow?).
    return head(:unprocessable_entity) if @entry.transaction.category_set_on_transfer_outflow?

    rule_input = @entry.rule_input_snapshot
    @entry.update!(entry_params)

    transaction = @entry.transaction

    transaction.record_category_usage!

    learn_category_rule(transaction)

    transaction.lock_saved_attributes!
    @entry.lock_saved_attributes!
    @entry.apply_immediate_rules_later(changed_from: rule_input)

    in_split_group = helpers.in_split_group?(@entry, params[:grouped])
    respond_to do |format|
      format.html { redirect_back_or_to transaction_path(@entry) }
      format.turbo_stream do
        render turbo_stream: [
          turbo_stream.replace(
            dom_id(transaction, "category_menu_mobile"),
            partial: "transactions/transaction_category",
            locals: { transaction: transaction, variant: "mobile", in_split_group: in_split_group }
          ),
          turbo_stream.replace(
            dom_id(transaction, "category_menu_desktop"),
            partial: "transactions/transaction_category",
            locals: { transaction: transaction, variant: "desktop", in_split_group: in_split_group }
          ),
          turbo_stream.replace(
            "category_name_mobile_#{transaction.id}",
            partial: "categories/category_name_mobile",
            locals: { transaction: transaction, entry: @entry }
          ),
          *flash_notification_stream_items
        ]
      end
    end
  end

  private
    def entry_params
      params.require(:entry).permit(:entryable_type, entryable_attributes: [ :id, :category_id ])
    end
end
