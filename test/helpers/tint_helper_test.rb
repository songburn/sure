require "test_helper"

class TintHelperTest < ActionView::TestCase
  test "the fill gets deeper when pointed at and deeper still once chosen" do
    shares = %w[--tint --tint-hover --tint-chosen].map { |name| tint_style("#2563eb")[/#{name}: color-mix\(in oklab, #2563eb (\d+)%/, 1].to_i }

    assert_equal shares.sort.uniq, shares
    assert_operator shares.first, :>, 0
  end

  test "a row that says it is chosen does not get lighter under the pointer" do
    assert_no_match(/hover:/, tint_classes(chosen: true))
    assert_match(/hover:/, tint_classes)
  end
end
