# An icon that leads a row of a list by itself, without the plate `DS::FilledIcon`
# lays under it. It is moved to where it looks centred (IconBalance), as nothing
# around it hides that its lines gather at one end.
#
# The 32px box keeps the room of a plate as the place to tap. The icon takes 24px
# of it, so a list gives the rest back to the text with `-mr-1` on the box's parent.
# `boxed: false` leaves the box out, where something around the icon is tapped.
#
# Decorative: the text beside it has to name what it stands for.
class DS::PlainIcon < DesignSystemComponent
  attr_reader :icon, :hex_color, :class_name, :boxed

  def initialize(icon:, hex_color: nil, class_name: nil, boxed: true)
    @icon = icon
    @hex_color = hex_color
    @class_name = class_name
    @boxed = boxed
  end

  def container_classes
    class_names("flex items-center justify-center shrink-0", class_name, "w-8 h-8" => boxed)
  end

  def container_styles
    "color: #{hex_color || "var(--color-gray-500)"};"
  end

  def icon_styles
    shift = IconBalance.translate(icon)
    "translate: #{shift};" if shift
  end
end
