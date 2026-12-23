require "test_helper"

class ThemeColorTest < ActiveSupport::TestCase
  EARLIER_COLORS = %w[
    #e99537 #4da568 #6471eb #db5a54 #df4e92 #c44fe9 #eb5429 #61c9ea #805dee #6ad28a
    #eab308 #407706 #b45309 #6b7280 #444CE7 #000000 #ffffff #ffff00 #0000ff
  ].freeze

  test "every colour reads in both themes" do
    (ThemeColor::PALETTE.keys + EARLIER_COLORS).each do |hex|
      color = ThemeColor.new(hex)

      assert_operator contrast(color.light, ThemeColor::LIGHT_SURFACE), :>=, ThemeColor::MIN_CONTRAST, "#{hex} in the light theme"
      assert_operator contrast(color.dark, ThemeColor::DARK_SURFACE), :>=, ThemeColor::MIN_CONTRAST, "#{hex} in the dark theme"
    end
  end

  test "the shades keep the hue of the colour" do
    { "#eab308" => :light, "#61c9ea" => :light, "#407706" => :dark, "#2563eb" => :dark }.each do |hex, theme|
      shade = ThemeColor.new(hex).public_send(theme)

      assert_not_equal hex, shade
      assert_in_delta hue(hex), hue(shade), 2, "#{hex} became #{shade}"
    end
  end

  test "a colour that reads already is left as it is" do
    assert_equal "#4a6a00", ThemeColor.new("#4a6a00").light
    assert_equal "#e99537", ThemeColor.new("#e99537").dark
  end

  test "the palette is told apart in both themes" do
    assert_equal ThemeColor::PALETTE.size, ThemeColor::PALETTE.values.uniq.size
  end

  test "css gives the browser both shades" do
    light, dark = ThemeColor::PALETTE.first

    assert_equal "light-dark(#{light}, #{dark})", ThemeColor.css(light)
    assert_equal ThemeColor.css("#444ce7"), ThemeColor.css("#444CE7")
  end

  private
    def contrast(hex, surface)
      ThemeColor.contrast(channels(hex), surface)
    end

    def channels(hex)
      hex.delete_prefix("#").scan(/../).map { |channel| channel.to_i(16) }
    end

    def hue(hex)
      Math.atan2(*ThemeColor.new(hex).send(:oklch).then { |_, chroma, angle| [ chroma * Math.sin(angle), chroma * Math.cos(angle) ] }) * 180 / Math::PI
    end
end
