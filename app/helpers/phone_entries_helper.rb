module PhoneEntriesHelper
  # The panel of a recorded operation's window: the whole screen, like the form of a new one.
  WINDOW_CLASSES = "relative overflow-clip max-lg:mx-0 in-data-keyboard:pb-0 in-data-keyboard:[&>div]:py-2".freeze

  # Whether a recorded operation opens in the phone's own window. A transfer has other fields.
  def phone_window?(entry)
    phone? && !entry.transaction.transfer?
  end

  def phone_window_options
    {
      variant: :drawer,
      content_class: WINDOW_CLASSES,
      data: { controller: "phone-entry", phone_entry_recorded_value: true, phone_entry_locale_value: I18n.locale }
    }
  end

  # Changes with what the deferred part of the form is made of, so a phone asks for it again only then.
  def phone_entry_rest_version
    lists = [ Current.family.categories, Current.family.tags, Current.family.merchants, accessible_accounts ]
    stamps = lists.map { |list| list.unscope(:order).pick(Arel.sql("COUNT(*)"), list.arel_table[:updated_at].maximum) }
    Digest::MD5.hexdigest([ Current.user.id, I18n.locale, Current.user.default_account_id, stamps ].to_json)
  end

  # The categories a tap away, by the type of the operation.
  def phone_entry_tiles
    frequent = Category::Frequent.new(Current.user)
    %w[outflow inflow].index_with { |side| frequent.for(side) }
  end

  # The categories on the tiles, with the parents a list of categories cannot do without.
  def phone_entry_tile_categories(tiles)
    ids = tiles.values.flatten.flat_map { |category| [ category.id, category.parent_id ] }.compact.uniq
    Current.family.categories.where(id: ids).to_a
  end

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
