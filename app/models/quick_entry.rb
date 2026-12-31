# One expense sent by a phone automation: the amount as the phone shows it and the merchant,
# each in its own field or both in `text` (the amount on the first line). Everything else is
# decided here, so the automation stays a single request: today's date in the family's time
# zone, the user's default account, and the category from the family's rules.
#
# The bank tells of the same payments (BankNotification), usually a moment later. Whichever comes
# second finds the operation of the first (QuickEntry::Reports) and only completes it.
class QuickEntry
  include ActiveModel::Model

  attr_accessor :user, :amount, :merchant, :text, :notes
  # What told of the payment ("wallet" or "bank"), when it was made, and what tells the same
  # notification sent twice from two equal payments.
  attr_accessor :reported_by, :paid_at, :key
  # `outcome` is :created, or what the payment was found as: :repeated, :known (told of by the other
  # source), :typed (by the person), :bill (a regular payment).
  attr_reader :entry, :outcome

  validate :amount_is_present
  validate :amount_is_readable
  validate :amount_is_positive
  validate :account_is_available

  def save
    return false unless valid?

    QuickEntry::Reports.serialize(user) do
      found = find_existing
      found ? complete(*found) : create
    end
    return false if errors.any?

    entry.sync_account_later if outcome.in?(%i[created bill])
    # A shop named by Wallet after the bank may have a rule too.
    entry.apply_immediate_rules_later if outcome.in?(%i[created bill]) || (outcome == :known && !bank?)
    true
  end

  def status
    outcome.in?(%i[created bill]) ? :recorded : :known
  end

  def message
    "#{entry.amount_money.format} · #{entry.name}"
  end

  private
    def bank?
      reported_by == "bank"
    end

    def source
      bank? ? "bank" : "wallet"
    end

    def time
      @time ||= paid_at || Time.current
    end

    # @return [Array(Entry, Symbol), nil]
    def find_existing
      payment = { user: user, amount: parsed_amount.amount, currency: parsed_amount.currency, at: time }

      if bank? && (entry = QuickEntry::Reports.repeated(account, user: user, key: key))
        return [ entry, :repeated ]
      end
      if (entry = QuickEntry::Reports.awaiting(source, account, other: bank? ? "wallet" : "bank", **payment))
        return [ entry, :known ]
      end
      return unless bank?

      if (entry = settle_bill)
        [ entry, :bill ]
      elsif (entry = QuickEntry::Reports.typed(account, **payment))
        [ entry, :typed ]
      end
    end

    def settle_bill
      QuickEntry::BillPayment.new(
        account, amount: parsed_amount.amount, currency: parsed_amount.currency, shop: merchant_text, date: time.to_date
      ).settle!
    end

    def complete(entry, outcome)
      @entry = entry
      @outcome = outcome
      return if outcome == :repeated

      name_the_shop unless bank?
      report
    end

    # Wallet came after the bank. It names the shop the way the family's rules know it.
    def name_the_shop
      given = QuickEntry::Reports.new(entry.transaction).given
      return if given.empty? || merchant_text.blank?

      entry.name = merchant_name if entry.name == given["name"]
      entry.notes = notes.to_s.presence if entry.notes == given["notes"]
      entry.save!
      return if entry.transaction.locked?(:merchant_id) || entry.transaction.merchant_id != given["merchant_id"]

      entry.transaction.update!(merchant: family_merchant)
    end

    def create
      @entry = account.entries.new(
        name: merchant_name,
        date: time.to_date,
        amount: parsed_amount.amount,
        currency: parsed_amount.currency,
        notes: notes.to_s.presence,
        entryable: Transaction.new
      )
      return errors.merge!(entry.errors) unless entry.save

      # Unlike a hand-typed transaction, the attributes are not locked: the name and the merchant
      # are the payment terminal's text, and a rule must be able to replace them.
      entry.transaction.update!(merchant: family_merchant) if merchant_text.present?
      Trip.mark(entry, user: user)
      @outcome = :created
      report(given: { "name" => entry.name, "notes" => entry.notes, "merchant_id" => entry.transaction.merchant_id })
    end

    def report(given: nil)
      QuickEntry::Reports.new(entry.transaction).add(source, user: user, at: time, key: key, given: given)
    end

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
