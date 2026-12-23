# Deleting a transfer together with the operations it is made of. Transfer#destroy! alone only
# unlinks them: both halves stay in their accounts as an ordinary expense and income.
module Transfer::WholeDeletion
  extend ActiveSupport::Concern

  class_methods do
    # Deletes an entry for a user. A half of a confirmed transfer takes the other half and the fees
    # along, unless the user may not delete those: then only this entry goes.
    #
    # @return [Array<Entry>] every entry deleted, for syncing their accounts
    def delete_entry!(entry, user:)
      transaction = entry.entryable if entry.transaction?
      # Not Transaction#transfer, which a fee may have too: deleting a fee keeps its transfer.
      transfer = transaction && (transaction.transfer_as_inflow || transaction.transfer_as_outflow)
      return transfer.destroy_with_entries! if transfer&.deletable_by?(user)

      entry.destroy_unless_split_part_transferred!
      [ entry ]
    end
  end

  # Both halves, then the fees and the BTC bought with the money.
  def all_entries
    [ outflow_transaction, inflow_transaction, *fee_transactions.includes(entry: :account) ].filter_map { |transaction| transaction&.entry } + BitcoinPurchase.entries_of(self).includes(:account).to_a
  end

  # A suggested match is not a transfer yet, and a part of a split goes only with its whole.
  def deletable_by?(user)
    entries = all_entries
    account_ids = entries.map(&:account_id).uniq

    confirmed? && entries.none?(&:split_child?) &&
      Account.writable_by(user).where(id: account_ids).pluck(:id).size == account_ids.size
  end

  # @return [Array<Entry>] the entries deleted
  def destroy_with_entries!
    entries = all_entries

    Transfer.transaction do
      destroy!
      # Read again: destroying the transfer deleted the fees and changed the halves.
      Entry.where(id: entries.map(&:id)).each(&:destroy!)
    end

    entries
  end
end
