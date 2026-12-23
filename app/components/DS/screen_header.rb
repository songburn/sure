# frozen_string_literal: true

# `DS::ScreenHeader` is the top of a screen that slides over a form on a phone:
# Back on the left and the title, or the block given, in the middle. `data`
# goes to the Back button. Pair it with the `swipe-back` controller.
class DS::ScreenHeader < DesignSystemComponent
  attr_reader :title, :data, :extra_classes

  def initialize(title:, data: {}, class: nil)
    @title = title
    @data = data
    @extra_classes = binding.local_variable_get(:class)
  end
end
