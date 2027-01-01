# What an operation is called when nobody named it: its category, or a word for having no name. Such
# a name says nothing about the shop.
class FilledInNames
  PLACEHOLDERS = %w[phone_entries.unnamed.outflow phone_entries.unnamed.inflow quick_entries.unnamed].freeze

  # The words for having no name alone, in any language: unlike a category, they never tell one
  # operation from another.
  def self.placeholders
    @placeholders ||= LanguagesHelper::SUPPORTED_LOCALES.flat_map do |locale|
      PLACEHOLDERS.map { |key| I18n.t(key, locale: locale) }
    end.uniq
  end

  def self.placeholder?(name)
    name = name.to_s.squish.downcase
    placeholders.any? { |placeholder| name == placeholder.downcase }
  end

  def initialize(family)
    @family = family
  end

  def to_a
    @to_a ||= categories + self.class.placeholders
  end

  # Also true for a category with a merchant after it (PhoneEntryForm#name_phone_entry).
  def include?(name)
    name = name.to_s.squish.downcase
    to_a.any? { |filled_in| name == filled_in.downcase || name.start_with?("#{filled_in.downcase} - ") }
  end

  private
    def categories
      @family.categories.flat_map { |category| [ category.name, category.display_name ] }.uniq
    end
end
