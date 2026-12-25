class PlainIconComponentPreview < ViewComponent::Preview
  # @param icon text
  def default(icon: "wifi")
    render DS::PlainIcon.new(icon: icon, hex_color: "#0891b2")
  end
end
