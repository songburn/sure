# Where an icon has to move to look centred when no plate frames it. Icons are
# drawn in a square, but the lines of some gather at one end of it: beside each
# other in a list, those seem to stand too high or too low.
module IconBalance
  PATH = Rails.root.join("config/icon_balance.yml")

  # The side of the square the icons are drawn in, the unit of the file.
  GRID = 24.0

  SHIFTS = YAML.load_file(PATH).freeze

  # Icons lists show besides those a category can be given.
  FIXED_ICONS = %w[arrow-right arrow-right-left circle-dashed receipt trending-up].freeze

  class << self
    # @return [String, nil] the value of the CSS property `translate`, as a share
    #   of the icon's own size; nil for an icon that looks centred already
    def translate(icon)
      shift = SHIFTS[icon.to_s]
      return if shift.nil? || shift.all?(&:zero?)

      shift.map { |units| "#{(units / GRID * 100).round(2)}%" }.join(" ")
    end

    def icons
      (Category.icon_codes + FIXED_ICONS).uniq.sort
    end
  end
end
