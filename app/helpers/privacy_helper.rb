module PrivacyHelper
  # Accounts whose transfers are hidden from both sides: they tell what the family owns.
  PRIVATE_TRANSFER_TYPES = %w[Vehicle Investment Crypto].freeze

  # Class for an entry's amount in privacy mode: spending stays readable,
  # money coming in turns into dots. A transfer between the family's own
  # accounts isn't income, so both its sides stay readable, except to or from
  # a vehicle or an investment. Given a list, it is for the list's total, which
  # has no transfers in it.
  def privacy_open_for(entries)
    hidden = entries.is_a?(Entry) ? incoming_entry?(entries) || private_transfer_entry?(entries) : entries.any? { |entry| incoming_entry?(entry) }
    "privacy-open" unless hidden
  end

  # The same for a transfer as a whole, recorded or planned.
  def privacy_open_for_transfer(from_account, to_account)
    "privacy-open" unless [ from_account, to_account ].compact.any? { |account| account.accountable_type.in?(PRIVATE_TRANSFER_TYPES) }
  end

  # The same for a recurring series: a bill is readable, an income isn't.
  def privacy_open_for_series(series)
    "privacy-open" unless series.typed_income? || (series.amount.negative? && !series.transfer?)
  end

  # A translation with an `amount` in it: privacy mode hides that alone, the words around it stay.
  def t_with_private_amount(key, amount, sign: "")
    before, after = t(key, amount: "#{sign}|").split("|", 2)
    # The first dot would touch the sign.
    gap = "[html.privacy-mode_&]:ml-0.5" if sign.present?
    safe_join([ before, tag.span(amount, class: [ "privacy-sensitive", gap ]), after ])
  end

  private
    def private_transfer_entry?(entry)
      return false unless entry.transaction? && entry.entryable.transfer?
      # The kind tells it even when the other side is not in the app.
      return true if entry.entryable.investment_contribution?

      transfer = entry.entryable.transfer
      privacy_open_for_transfer(entry.account, transfer && (transfer.from_account == entry.account ? transfer.to_account : transfer.from_account)).nil?
    end

    def incoming_entry?(entry)
      entry.amount.negative? && !(entry.transaction? && entry.entryable.transfer?)
    end
end
