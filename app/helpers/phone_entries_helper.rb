module PhoneEntriesHelper
  # What pending_entries.js needs to draw an operation the server does not have yet.
  def pending_entries_data(entry)
    currencies = [ *@account_currencies&.values, entry.currency, Current.family.currency ].uniq
    discard = CustomConfirm.new(
      destructive: true,
      title: t("phone_entries.pending.discard_title"),
      body: t("phone_entries.pending.discard_body"),
      btn_text: t("phone_entries.pending.discard")
    )

    {
      pending_entries: true,
      locale: I18n.locale,
      formats: currencies.index_with { |currency| Money.new(1, currency).format_options.slice(:unit, :precision, :delimiter, :separator, :format) },
      outflow: t("phone_entries.unnamed.outflow"),
      inflow: t("phone_entries.unnamed.inflow"),
      uncategorized: Category.uncategorized.display_name,
      discard: discard.to_data_attribute
    }
  end
end
