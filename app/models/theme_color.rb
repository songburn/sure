# A colour a user has picked, as shown in the light and in the dark theme. One hex
# is stored; each theme gets a shade of the same hue that reads on its surfaces.
class ThemeColor
  # The pickable colours: the stored hex, which is the light theme's shade, and
  # its counterpart for the dark theme. Rows of ten by hue: bright, deep, darkest
  # (lightest in the dark theme), then muted ones and greys.
  PALETTE = {
    "#cc0021" => "#ff6661", "#a74d03" => "#f47301", "#886005" => "#c99005", "#557100" => "#7fa705", "#05773b" => "#01b05a",
    "#047473" => "#01aaa7", "#056ca6" => "#09a0f2", "#4f4bfa" => "#8192ff", "#942ce1" => "#bc7cfd", "#c3027b" => "#f565ad",
    "#a00218" => "#fe9e96", "#843b01" => "#ffa16a", "#6b4a00" => "#ebad2e", "#425802" => "#9fc550", "#015d2d" => "#5dcd82",
    "#025a59" => "#04cbc8", "#005484" => "#6cc0ff", "#3e2add" => "#a6b5fe", "#7703bc" => "#cfa7fe", "#990060" => "#ff98c6",
    "#79010f" => "#ffc3bd", "#622b01" => "#fec5a6", "#4f3602" => "#ffc865", "#2f4001" => "#b4e057", "#02441f" => "#65e991",
    "#024241" => "#0ee6e3", "#013e62" => "#a5d7fe", "#2c2995" => "#c5d0fe", "#561685" => "#e0c7fe", "#730247" => "#fec0da",
    "#855553" => "#d19f9c", "#80593f" => "#cba388", "#6a6235" => "#b3ac80", "#446a4c" => "#8eb495", "#2e6977" => "#7db3c1",
    "#506187" => "#99abd2", "#775779" => "#c1a1c3", "#686868" => "#9a9a9a", "#505050" => "#c2c2c2", "#3b3b3b" => "#e5e5e5"
  }.freeze

  # Badges set their name in the colour, so it has to pass WCAG AA for text.
  MIN_CONTRAST = 4.5

  # The harder of the surfaces a badge lies on, --color-container and
  # --color-container-inset, in each theme.
  LIGHT_SURFACE = [ 0xF7, 0xF7, 0xF7 ].freeze
  DARK_SURFACE = [ 0x24, 0x24, 0x24 ].freeze

  # The tint badges and icon circles lay under the colour.
  TINT = 0.1

  SEARCH_STEPS = 12

  CSS_CACHE = Concurrent::Map.new
  private_constant :CSS_CACHE

  class << self
    # The CSS value to use wherever the colour is displayed. The browser takes
    # the side of the active theme, so cached markup suits both.
    def css(hex)
      CSS_CACHE.compute_if_absent(hex) do
        color = new(hex)
        "light-dark(#{color.light}, #{color.dark})"
      end
    end

    def contrast(rgb, surface)
      tinted = rgb.zip(surface).map { |channel, base| channel * TINT + base * (1 - TINT) }
      darker, lighter = [ luminance(rgb), luminance(tinted) ].sort
      (lighter + 0.05) / (darker + 0.05)
    end

    private
      def luminance(rgb)
        red, green, blue = rgb.map { |channel| linear(channel / 255.0) }
        0.2126 * red + 0.7152 * green + 0.0722 * blue
      end

      def linear(value)
        value <= 0.04045 ? value / 12.92 : ((value + 0.055) / 1.055)**2.4
      end
  end

  def initialize(hex)
    @hex = hex.downcase
  end

  def light
    return hex if PALETTE.key?(hex)

    @light ||= readable_on(LIGHT_SURFACE, towards: 0.0)
  end

  def dark
    @dark ||= PALETTE[hex] || readable_on(DARK_SURFACE, towards: 1.0)
  end

  private
    attr_reader :hex

    # The colour itself when it reads on the surface, otherwise the nearest
    # lightness that does, with the hue kept.
    def readable_on(surface, towards:)
      return hex if self.class.contrast(rgb, surface) >= MIN_CONTRAST

      lightness, chroma, hue = oklch
      failing, passing = lightness, towards
      SEARCH_STEPS.times do
        middle = (failing + passing) / 2
        if self.class.contrast(to_rgb(middle, chroma, hue), surface) >= MIN_CONTRAST
          passing = middle
        else
          failing = middle
        end
      end

      format("#%02x%02x%02x", *to_rgb(passing, chroma, hue))
    end

    def rgb
      hex.delete_prefix("#").scan(/../).map { |channel| channel.to_i(16) }
    end

    # OKLab conversions: https://bottosson.github.io/posts/oklab/
    def oklch
      red, green, blue = rgb.map { |channel| self.class.send(:linear, channel / 255.0) }
      l = Math.cbrt(0.4122214708 * red + 0.5363325363 * green + 0.0514459929 * blue)
      m = Math.cbrt(0.2119034982 * red + 0.6806995451 * green + 0.1073969566 * blue)
      s = Math.cbrt(0.0883024619 * red + 0.2817188376 * green + 0.6299787005 * blue)
      a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
      b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s

      [ 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, Math.hypot(a, b), Math.atan2(b, a) ]
    end

    # A light or dark shade cannot always hold the full chroma on a screen, so
    # it gives up chroma rather than shift its hue.
    def to_rgb(lightness, chroma, hue)
      channels = linear_rgb(lightness, chroma, hue)
      unless displayable?(channels)
        low, high = 0.0, chroma
        SEARCH_STEPS.times do
          middle = (low + high) / 2
          displayable?(linear_rgb(lightness, middle, hue)) ? low = middle : high = middle
        end
        channels = linear_rgb(lightness, low, hue)
      end

      channels.map { |value| (encode(value.clamp(0.0, 1.0)) * 255).round }
    end

    def linear_rgb(lightness, chroma, hue)
      a, b = chroma * Math.cos(hue), chroma * Math.sin(hue)
      l = (lightness + 0.3963377774 * a + 0.2158037573 * b)**3
      m = (lightness - 0.1055613458 * a - 0.0638541728 * b)**3
      s = (lightness - 0.0894841775 * a - 1.2914855480 * b)**3

      [
        4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
        -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
        -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s
      ]
    end

    def displayable?(channels)
      channels.all? { |value| value.between?(-0.0001, 1.0001) }
    end

    def encode(value)
      value <= 0.0031308 ? value * 12.92 : 1.055 * value**(1 / 2.4) - 0.055
    end
end
