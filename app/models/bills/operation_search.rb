# Operations already recorded that may be the payment of a cycle, for a person to pick from. Only
# accounts the person may see, and never one that pays something already.
class Bills::OperationSearch
  LIMIT = 10
  DAYS_AROUND = 40

  attr_reader :occurrence, :user, :query

  def initialize(occurrence, user:, query: nil)
    @occurrence = occurrence
    @user = user
    @query = query.to_s.strip
  end

  # The closest in amount first, then in date. Words look further than the days around the due date:
  # what is searched for is often the operation those days leave out.
  # @return [Array<Entry>]
  def entries
    @entries ||= (query.present? ? named : around_due_date).order(closeness).limit(LIMIT).includes(:account).to_a
  end

  # The operation, if it may be picked at all.
  # @return [Entry, nil]
  def find(id)
    pickable.find_by(id: id)
  end

  private
    def named
      pickable.where("entries.name ILIKE :words OR entries.notes ILIKE :words", words: "%#{Entry.sanitize_sql_like(query)}%")
    end

    def around_due_date
      due = occurrence.effective_due_on
      pickable.where(date: (due - DAYS_AROUND)..(due + DAYS_AROUND))
    end

    def pickable
      scope = user.family.entries
                  .where(account_id: Account.accessible_by(user).select(:id), entryable_type: "Transaction")
                  .where(series.amount.negative? ? "entries.amount < 0" : "entries.amount > 0")
                  .where(date: ..Date.current)
                  .where.not(id: paying)
                  .not_excluded_or_split_parent
      return scope if series.transfer?

      scope.where.not(entryable_id: Transaction.where(kind: Transaction::TRANSFER_KINDS).select(:id))
    end

    def paying
      RecurringTransaction::Allocator.active_allocations(RecurringAllocation.confirmed).where.not(entry_id: nil).select(:entry_id)
    end

    def series
      occurrence.recurring_transaction
    end

    # An amount in another currency says nothing about closeness.
    def closeness
      remaining = occurrence.remaining_amount
      target = remaining.positive? ? remaining : occurrence.resolved_expected_amount
      Arel.sql(Entry.sanitize_sql_array([
        "entries.currency <> ?, ABS(ABS(entries.amount) - ?), ABS(entries.date - ?), entries.created_at DESC",
        occurrence.currency, target, occurrence.effective_due_on
      ]))
    end
end
