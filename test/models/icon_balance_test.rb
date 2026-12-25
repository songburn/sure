require "test_helper"

class IconBalanceTest < ActiveSupport::TestCase
  test "every icon a list can show has been measured" do
    assert_equal IconBalance.icons, IconBalance::SHIFTS.keys.sort,
      "Run `bin/rails icons:balance` after changing the icons of the categories"
  end

  test "an icon moves by a share of its own size" do
    x, y = IconBalance::SHIFTS.fetch("wifi")

    assert_operator y, :>, 0, "the fan of wifi is at the top, so it has to come down"
    assert_equal "#{(x / 24 * 100).round(2)}% #{(y / 24 * 100).round(2)}%", IconBalance.translate("wifi")
  end

  test "an icon that is centred or unknown stays where it is" do
    assert_nil IconBalance.translate("circle-dashed")
    assert_nil IconBalance.translate("no-such-icon")
    assert_nil IconBalance.translate(nil)
  end

  test "no icon leaves its place by more than a tenth of its size" do
    assert_operator IconBalance::SHIFTS.values.flatten.map(&:abs).max, :<, 2.4
  end
end
