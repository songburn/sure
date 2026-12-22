# Fills a trip from the spending recorded during its dates: the member sees all of it and
# unticks what does not belong. What the trip holds outside its dates is left alone.
class Trip::Collection
  attr_reader :trip, :user

  def initialize(trip, user:)
    @trip = trip
    @user = user
  end

  def entries
    @entries ||= trip.family.entries
      .where(account_id: trip.family.accounts.annotatable_by(user).select(:id))
      .joins("JOIN transactions ON transactions.id = entries.entryable_id AND entries.entryable_type = 'Transaction'")
      .where(date: trip.dates, excluded: false)
      .where("entries.amount > 0")
      .where.not(transactions: { kind: Transaction::TRANSFER_KINDS })
      .preload(:account, entryable: [ :category, :merchant, :tags ])
      .reverse_chronological
      .to_a
  end

  # What the trip already has. For a trip that has nothing yet everything is ticked, except
  # the family's regular bills: rent and subscriptions are paid wherever one is.
  def ticked?(entry)
    collected_ids.any? ? collected_ids.include?(entry.id) : bill_entry_ids.exclude?(entry.id)
  end

  def update!(entry_ids)
    wanted = entry_ids.map(&:to_s).to_set

    Trip.transaction do
      entries.each do |entry|
        next if wanted.include?(entry.id) == collected_ids.include?(entry.id)

        wanted.include?(entry.id) ? trip.add(entry.transaction) : trip.remove(entry.transaction)
      end
    end
  end

  private
    def collected_ids
      @collected_ids ||= entries.select { |entry| entry.transaction.tags.any? { |tag| tag.id == trip.tag_id } }.map(&:id).to_set
    end

    def bill_entry_ids
      @bill_entry_ids ||= RecurringAllocation.to_family_bills(trip.family).where(entry_id: entries.map(&:id)).pluck(:entry_id).to_set
    end
end
