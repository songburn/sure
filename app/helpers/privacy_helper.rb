module PrivacyHelper
  # Class for an entry's amount in privacy mode: spending stays readable,
  # money coming in turns into dots. A transfer between the family's own
  # accounts isn't income, so both its sides stay readable.
  def privacy_open_for(*entries)
    "privacy-open" if entries.flatten.none? { |entry| incoming_entry?(entry) }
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
    def incoming_entry?(entry)
      entry.amount.negative? && !(entry.transaction? && entry.entryable.transfer?)
    end
end
