require "test_helper"

class DS::PlainIconTest < ViewComponent::TestCase
  test "draws the icon in its colour, without a plate" do
    render_inline(DS::PlainIcon.new(icon: "wifi", hex_color: "#123456"))

    plate = page.find("span[aria-hidden='true']")
    assert_equal "color: #123456;", plate[:style]
    assert_no_selector ".rounded-full, .border"
  end

  test "moves the icon to where it looks centred" do
    render_inline(DS::PlainIcon.new(icon: "wifi"))

    assert_includes page.find("svg")[:style], "translate: #{IconBalance.translate("wifi")}"
  end

  test "leaves an icon that is centred already alone" do
    render_inline(DS::PlainIcon.new(icon: "circle-dashed"))

    assert_nil page.find("svg")[:style]
  end

  test "takes no more room than the icon without the box" do
    render_inline(DS::PlainIcon.new(icon: "wifi", boxed: false))

    assert_selector "span > svg"
    assert_no_selector ".w-8, .h-8"
  end

  test "keeps its room without an icon" do
    render_inline(DS::PlainIcon.new(icon: nil))

    assert_selector "span.w-8.h-8"
    assert_no_selector "svg"
  end
end
