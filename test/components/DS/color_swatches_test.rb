require "test_helper"

class DS::ColorSwatchesTest < ViewComponent::TestCase
  test "renders a radio per colour, shown as display says" do
    render_swatches(current: "#111111", display: ->(hex) { "light-dark(#{hex}, #ffffff)" })

    assert_selector "input[type='radio'][name='category[color]']", count: 2, visible: :all
    assert_selector "input[value='#111111'][checked][data-color-icon-picker-css-param='light-dark(#111111, #ffffff)']", visible: :all
  end

  test "keeps a current colour from outside the list" do
    render_swatches(current: "#abcdef")

    assert_selector "input[type='radio']", count: 3, visible: :all
    assert_selector "input[value='#abcdef'][checked]", visible: :all
  end

  private
    def render_swatches(current:, **options)
      form = StyledFormBuilder.new("category", Category.new(color: current), vc_test_controller.view_context, {})
      render_inline DS::ColorSwatches.new(form: form, method: :color, colors: %w[#111111 #222222], **options)
    end
end
