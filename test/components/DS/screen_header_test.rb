require "test_helper"

class DS::ScreenHeaderTest < ViewComponent::TestCase
  test "shows Back and the title" do
    render_inline DS::ScreenHeader.new(title: "Category", data: { action: "form#close" })

    assert_selector "button[type='button'][data-action='form#close']", text: "Back"
    assert_selector "h3:not(.sr-only)", text: "Category"
  end

  test "a block takes the place of the title, which stays for screen readers" do
    render_inline(DS::ScreenHeader.new(title: "Category")) { "Icon" }

    assert_selector "h3.sr-only", text: "Category"
    assert_text "Icon"
  end
end
