# Who told the app about a payment: the person who typed it, Wallet, the bank. One payment can be
# told of twice, so each operation remembers its reports, and a second one finds it instead of
# adding another operation (QuickEntry).
#
# Kept in `transactions.extra`, because an entry itself does not say whose it is.
class QuickEntry::Reports
  KEY = "quick_entry".freeze

  # Two reports of one payment come this close to each other.
  WINDOW = 10.minutes

  LOCK_NAMESPACE = 8_402
  private_constant :LOCK_NAMESPACE

  class << self
    # Reports of one person are handled one at a time: the bank and Wallet may send theirs together.
    def serialize(user)
      Transaction.transaction do
        Transaction.lease_connection.execute(
          Transaction.sanitize_sql_array([ "SELECT pg_advisory_xact_lock(?, hashtext(?))", LOCK_NAMESPACE, user.id.to_s ])
        )
        yield
      end
    end

    # The operation this very notification was written as, when the phone sends it again.
    def repeated(account, user:, key:)
      return if key.blank?

      with_report(account, user_id: user.id, key: key).first
    end

    # The payment `other` has told of around that time and `source` has not.
    # @return [Entry, nil] the nearest one, so two equal payments in a row stay two
    def awaiting(source, account, user:, other:, amount:, currency:, at:)
      same_payment(account, user, amount, currency)
        .where(date: (at - WINDOW).to_date..(at + WINDOW).to_date)
        .filter { |entry| (reports = new(entry.transaction)).told_by?(other) && !reports.told_by?(source) }
        .map { |entry| [ entry, (new(entry.transaction).time_of(other) - at).abs ] }
        .select { |_, distance| distance <= WINDOW }
        .min_by(&:last)&.first
    end

    # What the person typed on that day before the bank told of it.
    def typed(account, user:, amount:, currency:, at:)
      same_payment(account, user, amount, currency)
        .where(date: at.to_date)
        .order(:created_at)
        .detect { |entry| (reports = new(entry.transaction)).told_by?("person") && !reports.told_by?("bank") }
    end

    # What the database says now: the report may have come with another request.
    def told_by?(source, entry)
      transaction = Transaction.uncached { Transaction.find_by(id: entry.entryable_id) }
      transaction.present? && new(transaction).told_by?(source)
    end

    private
      def with_report(account, **data)
        told = Transaction.where("transactions.extra @> ?", { KEY => data }.to_json)
        account.entries.where(entryable_type: "Transaction", entryable_id: told.select(:id)).includes(:entryable)
      end

      def same_payment(account, user, amount, currency)
        with_report(account, user_id: user.id).where(amount: amount, currency: currency)
      end
  end

  def initialize(transaction)
    @transaction = transaction
  end

  def told_by?(source)
    data.key?(source)
  end

  def time_of(source)
    Time.iso8601(data.fetch(source))
  end

  # `given` is what the app itself filled in, so that a later report may improve on it and leave
  # alone what a person has changed.
  #
  # Written past the callbacks: this is no edit of the operation, and what the save before it
  # changed must stay readable.
  def add(source, user:, at: Time.current, key: nil, given: nil)
    added = { "user_id" => user.id, source => at.iso8601(3), "key" => key, "given" => given }.compact
    @transaction.update_columns(extra: @transaction.extra.to_h.merge(KEY => data.merge(added)))
  end

  def given
    data["given"].to_h
  end

  private
    def data
      @transaction.extra.to_h[KEY].to_h
    end
end
