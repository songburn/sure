# A piece of a long list of transactions, the newest first. It ends where a day does: the heading of a
# day counts and sums up what is under it, so a day is never divided.
class Transaction::ListChunk
  FIRST_SIZE = 20
  NEXT_SIZE = 50

  # @param scope [ActiveRecord::Relation<Transaction>] joined to entries
  # @param size [Integer] at least so many, if there are
  # @param before [Date, nil] continues the list whose last day this was
  # @param since [Date, nil] goes on at least down to this day
  def initialize(scope, size:, before: nil, since: nil)
    @scope = without_second_legs(scope)
    @scope = @scope.where(entries: { date: ...before }) if before
    @size = size
    @since = since
  end

  def transactions
    (last_day ? @scope.where(entries: { date: last_day.. }) : @scope).reverse_chronological
  end

  def more?
    last_day.present? && @scope.where(entries: { date: ...last_day }).exists?
  end

  # @return [Date, nil] nil when the list ends before it is full
  def last_day
    return @last_day if defined?(@last_day)

    day = @scope.reverse_chronological.offset(@size - 1).limit(1).pick("entries.date")
    @last_day = day && [ day, @since ].compact.min
  end

  private
    # A transfer is one row. The two sides may lie on different days, so in different chunks.
    def without_second_legs(scope)
      listed = scope.reselect("transactions.id")
      scope.where.not(id: Transfer.where(outflow_transaction_id: listed).select(:inflow_transaction_id))
    end
end
