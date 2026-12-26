module PhoneEntriesHelper
  # A phone says once that its keyboard is there, so the window makes room for it by transitions. All
  # of them last the same, or the rows would drift apart on the way: nothing in here may change its
  # height with the keyboard at once.
  MOTION = "motion-safe:duration-keyboard motion-safe:ease-keyboard".freeze
  # The panel of the window, for a new operation and a recorded one: the whole screen above the
  # keyboard, whose height is --keyboard (phone_entry_controller). Its shadow, two copies of it one
  # under the other, keeps the page from showing around the keyboard.
  WINDOW_CLASSES = "relative self-start overflow-clip max-lg:mx-0 [&>div>div]:flex [&>div>div]:flex-col " \
                   "max-lg:shadow-[0_25vh_var(--color-container),0_50vh_var(--color-container)] " \
                   "in-data-keyboard:h-[calc(100%-var(--keyboard))] in-data-keyboard:pb-0 in-data-keyboard:[&>div]:py-2".freeze
  WINDOW_MOTION = "motion-safe:transition-[height,padding] #{MOTION} motion-safe:[&>div]:transition-[padding] " \
                  "motion-safe:[&>div]:duration-keyboard motion-safe:[&>div]:ease-keyboard".freeze
  # A section under a heading («More»), which waits for the keyboard to close unless it is open.
  SECTION_CLASSES = "[&:not([open])]:max-h-14 in-data-keyboard:[&:not([open])]:max-h-0 in-data-keyboard:[&:not([open])]:my-0 " \
                    "in-data-keyboard:[&:not([open])]:opacity-0 in-data-keyboard:[&:not([open])]:invisible " \
                    "in-data-keyboard:[&:not([open])]:overflow-hidden motion-safe:transition-[max-height,margin,opacity,visibility] #{MOTION}".freeze
  # The row of the type and the button that closes the window.
  TYPES_CLASSES = "flex items-center gap-2 [&_.segmented-control_svg]:hidden".freeze
  # Fields one under the other, closer together while the keyboard is open.
  COLUMN_CLASSES = "flex flex-col gap-3 in-data-keyboard:gap-2 motion-safe:transition-[gap] #{MOTION}".freeze
  # The column of the fields; the tiles of categories take the height that is left in it.
  FIELDS_CLASSES = "group/entry grow #{COLUMN_CLASSES}".freeze
  # In the window of a recorded operation, that column with the rows only some operations have.
  BODY_CLASSES = "in-data-keyboard:grow flex flex-col gap-3 in-data-keyboard:gap-2 pb-3 in-data-keyboard:pb-0 " \
                 "motion-safe:transition-[gap,padding] #{MOTION}".freeze

  # Whether a recorded operation opens in the phone's own window. A transfer has other fields.
  def phone_window?(entry)
    phone? && !entry.transaction.transfer?
  end

  # What the dialog of either window is made with.
  def phone_window_options(**data)
    {
      variant: :drawer,
      content_class: "#{WINDOW_CLASSES} #{WINDOW_MOTION}",
      data: {
        controller: "phone-entry currency-screen",
        action: "currency-screen:closed->phone-entry#askAmount",
        phone_entry_names_url_value: phone_entry_names_path,
        phone_entry_locale_value: I18n.locale,
        currency_screen_locale_value: I18n.locale,
        **data
      }
    }
  end

  # «×» of these windows, which slide away; that of DS::Dialog closes at once.
  def phone_close_button
    render DS::Button.new(
      variant: "icon",
      size: :sm,
      class: "ml-auto shrink-0",
      icon: "x",
      title: t("ds.dialog.close"),
      aria_label: t("ds.dialog.close"),
      data: { action: "phone-entry#close" }
    )
  end

  # The type a new operation starts with.
  def phone_entry_nature
    params.dig(:entry, :nature) || params[:nature] || "outflow"
  end

  # Whether the type, the amount and the day are not the user's to change.
  def phone_entry_locked?(entry)
    entry.linked? || entry.split_child? || entry.split_parent? || !can_edit_entry?
  end

  # A group of fields saved together: a part of the given form or, in a recorded operation, a form of
  # its own that saves itself. Its box is left out, so the fields lie the same in both.
  def phone_entry_part(entry, form, &fields)
    return capture(form, &fields) if form

    styled_form_with(model: entry, url: transaction_path(entry), class: "contents", data: { controller: "auto-submit-form" }) do |own|
      safe_join([ (hidden_field_tag(:grouped, "true", id: nil) if params[:grouped] == "true"), capture(own, &fields) ])
    end
  end

  # Changes with what the deferred part of the form is made of, so a phone asks for it again only then.
  def phone_entry_rest_version
    lists = [ Current.family.categories, Current.family.tags, Current.family.merchants, accessible_accounts ]
    stamps = lists.map { |list| list.unscope(:order).pick(Arel.sql("COUNT(*)"), list.arel_table[:updated_at].maximum) }
    Digest::MD5.hexdigest([ Current.user.id, I18n.locale, Current.user.default_account_id, stamps ].to_json)
  end

  # The categories a tap away, by the type of the operation.
  def phone_entry_tiles
    @phone_entry_tiles ||= begin
      frequent = Category::Frequent.new(Current.user)
      %w[outflow inflow].index_with { |side| frequent.for(side) }
    end.tap { |tiles| Rails.cache.write(phone_entry_tile_counts_key, tiles.transform_values(&:size)) }
  end

  # How many they are, for the window still loading: as counted here or the last time, without asking
  # the database. A wrong guess only costs a row of tiles moving once.
  def phone_entry_tile_counts
    @phone_entry_tiles&.transform_values(&:size) || Rails.cache.read(phone_entry_tile_counts_key) ||
      { "outflow" => Category::Frequent::LIMIT, "inflow" => Category::Frequent::LIMIT }
  end

  # The grid for that many categories and «All»: a row or two of squares, a quarter of the width less
  # the margins and gaps. With the keyboard open that is only the most it takes of the height left,
  # and what the tiles hold is the least.
  def phone_entry_grid_classes(count)
    class_names(
      "grid grid-cols-4 auto-rows-fr gap-2 grow shrink-0 in-data-keyboard:min-h-0 motion-safe:transition-[min-height] #{MOTION}",
      count > 3 ? "min-h-[calc(50vw-20px)] max-h-[calc(50vw-20px)]" : "min-h-[calc(25vw-14px)] max-h-[calc(25vw-14px)]"
    )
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

  private
    def phone_entry_tile_counts_key
      [ "phone_entry_tile_counts", Current.user.id ]
    end
end
