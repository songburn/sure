# One expense sent by a phone automation: the amount as the phone shows it and the merchant,
# each in its own field or both in `text` (the amount on the first line). Everything else is
# decided here, so the automation stays a single request: today's date in the family's time
# zone, the user's default account, and the category from the family's rules.
class QuickEntry
  include ActiveModel::Model

  attr_accessor :user, :amount, :merchant, :text, :notes
  attr_reader :entry

  validate :amount_is_present
  validate :amount_is_readable
  validate :amount_is_positive
  validate :account_is_available

  def save
    return false unless valid?

    @entry = account.entries.new(
      name: merchant_name,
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

    # Unlike a hand-typed transaction, the attributes are not locked: the name and the merchant
    # are the payment terminal's text, and a rule must be able to replace them.
    entry.transaction.update!(merchant: family_merchant) if merchant_text.present?
    Trip.mark(entry, user: user)
    entry.sync_account_later
    entry.apply_immediate_rules_later
    true
  end

  private
    def amount_text
      (amount.presence || text.to_s.partition(/\R/).first).to_s.strip
    end

    def merchant_text
      (merchant.presence || text.to_s.partition(/\R/).last).to_s.squish
    end

    def merchant_name
      merchant_text.presence || I18n.t("quick_entries.unnamed")
    end

    # Terminals of one shop don't agree on capitals.
    def family_merchant
      user.family.merchants.find_by("LOWER(merchants.name) = LOWER(?)", merchant_text) ||
        FamilyMerchant.find_or_create_with_name(user.family, merchant_text).first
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

    # Wallet sometimes runs the automation before it knows the amount.
    def amount_is_present
      errors.add(:base, :missing_amount, merchant: merchant_name.truncate(40)) if amount_text.blank?
    end

    def amount_is_readable
      errors.add(:base, :unreadable_amount, text: amount_text.truncate(40)) unless amount_text.blank? || parsed_amount
    end

    # Wallet also reports zero-amount card checks.
    def amount_is_positive
      errors.add(:base, :zero_amount) if parsed_amount && !parsed_amount.amount.positive?
    end

    def account_is_available
      errors.add(:base, :no_default_account) unless account
    end
end
