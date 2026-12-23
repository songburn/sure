# Deletes a transfer with both of its operations. TransfersController#destroy only unlinks them.
class Transfers::DeletionsController < ApplicationController
  def create
    transfer = Transfer.where(inflow_transaction_id: Current.family.transactions.select(:id)).find(params[:transfer_id])

    if transfer.deletable_by?(Current.user)
      transfer.destroy_with_entries!.map(&:account).uniq.each(&:sync_later)
      redirect_back_or_to transactions_url, notice: t(".success")
    else
      redirect_back_or_to transactions_url, alert: t("accounts.not_authorized")
    end
  end
end
