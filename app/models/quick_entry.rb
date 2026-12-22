# One expense sent as raw text by a phone automation: the first line is the amount as
# the phone shows it, the rest is the merchant. Everything else is decided here, so the
# automation stays a single request: today's date in the family's time zone, the user's
# default account, and the category from the family's rules.
class QuickEntry
  include ActiveModel::Model

  attr_accessor :user, :text, :notes
  attr_reader :entry

  validate :amount_is_readable
  validate :amount_is_positive
  validate :account_is_available

  def save
    return false unless valid?

    @entry = account.entries.new(
      name: merchant,
      date: Date.current,
      amount: parsed_amount.amount,
      currency: parsed_amount.currency,
      notes: notes.to_s.presence,
      entryable: Transaction.new
    )

    unless entry.save
      errors.merge!(entry.errors)
      return false
    end

    # Unlike a hand-typed transaction, the attributes are not locked: the name is the
    # payment terminal's text, and a rule must be able to rename it.
    Trip.mark(entry, user: user)
    entry.sync_account_later
    entry.apply_immediate_rules_later
    true
  end

  private
    def amount_text
      text.to_s.partition(/\R/).first.strip
    end

    def merchant
      text.to_s.partition(/\R/).last.squish.presence || I18n.t("quick_entries.unnamed")
    end

    def parsed_amount
      return @parsed_amount if defined?(@parsed_amount)

      @parsed_amount = AmountText.parse(amount_text, default_currency: user.family.currency, local_currency: Trip.for(user)&.currency)
    end

    def account
      return @account if defined?(@account)

      default = user.default_account_for_transactions
      @account = default if default && AccountPolicy.new(user, default).permits?(:write)
    end

    def amount_is_readable
      errors.add(:base, :unreadable_amount, text: amount_text.truncate(40)) unless parsed_amount
    end

    # Wallet also reports zero-amount card checks.
    def amount_is_positive
      errors.add(:base, :zero_amount) if parsed_amount && !parsed_amount.amount.positive?
    end

    def account_is_available
      errors.add(:base, :no_default_account) unless account
    end
end
