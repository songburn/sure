# frozen_string_literal: true

# `DS::ColorSwatches` is a grid of colour circles backed by radio buttons. It
# goes inside a `color-icon-picker`, which previews the picked colour.
#
# `display` turns a stored hex into the CSS colour to show, for colours that
# have a shade per theme. A current colour from outside the list, picked when
# there was a free choice or set by an import, is kept as one more circle.
class DS::ColorSwatches < DesignSystemComponent
  attr_reader :form, :method

  def initialize(form:, method:, colors:, display: :itself.to_proc)
    @form = form
    @method = method
    @colors = colors
    @display = display
  end

  def colors
    current = form.object.public_send(method)
    current.blank? || @colors.include?(current) ? @colors : [ *@colors, current ]
  end

  def css(color)
    @display.call(color)
  end
end
