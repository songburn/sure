# A choice in a colour of its own, a category or a tag: one rounded shape filled with a tint of that
# colour, and once chosen with the colour itself, under a text and an icon of the theme: white in the
# light one, black in the dark one. What lies in it has no background or border of its own.
#
# The colour has to be one of ThemeColor: a raw one may be too pale for the text on it.
module TintHelper
  SHAPE = "rounded-lg text-primary bg-(--tint) hover:bg-(--tint-hover) " \
          "aria-selected:bg-(--tint-chosen) aria-selected:text-inverse aria-selected:[--tint-ink:var(--utility-text-inverse)]! " \
          "aria-pressed:bg-(--tint-chosen) aria-pressed:text-inverse aria-pressed:[--tint-ink:var(--utility-text-inverse)]!".freeze
  CHOSEN_SHAPE = "rounded-lg bg-(--tint-chosen) text-inverse [--tint-ink:var(--utility-text-inverse)]!".freeze

  # A badge keeps its look for where it is copied to: scripts take it out of the row.
  BARE_BADGE = "[&_span[title]]:bg-transparent! [&_span[title]]:border-transparent! [&_span[title]]:px-0! " \
               "[&_span[title]]:gap-2.5! [&_span[title]]:text-inherit! [&_span[title]_svg]:size-5 " \
               "[&_span[title]_svg]:text-(--tint-ink) [&_span[title]_svg]:[translate:var(--icon-shift)]".freeze

  # A subcategory starts to the right of its parent, with its arrow before the shape, on the page.
  NESTED = "relative ml-6".freeze
  NESTED_ARROW = "absolute -left-5 top-1/2 -translate-y-1/2 text-(--tint-chosen)".freeze

  # The shares of the colour in the fill.
  TINTS = { "--tint": 10, "--tint-hover": 16, "--tint-chosen": 100 }.freeze

  # @param chosen [Boolean] for a row that says so itself. The others go by aria-selected and
  #   aria-pressed, which scripts set.
  def tint_classes(chosen: false)
    chosen ? CHOSEN_SHAPE : SHAPE
  end

  def tint_style(color)
    tints = TINTS.map { |name, share| "#{name}: color-mix(in oklab, #{color} #{share}%, transparent);" }
    [ "--tint-ink: #{color};", *tints ].join(" ")
  end
end
