require "test_helper"

# The movements of the fork's own screens take their time and their easing from the design tokens
# (family/DESIGN.md). A number written in place would drift away from the others.
class MotionTokensTest < ActiveSupport::TestCase
  FILES = %w[
    app/helpers/phone_entries_helper.rb
    app/views/phone_entries/**/*.erb
    app/views/shared/_floating_add.html.erb
    app/views/transactions/_opening.html.erb
    app/javascript/controllers/phone_entry*_controller.js
    app/javascript/utils/motion*.js
    app/javascript/utils/page_motion.js
    app/javascript/utils/phone_entry_motion.js
  ].freeze
  BY_HAND = /\bduration-\[?\d|\bease-(?:in|out|linear|\[)|cubic-bezier\(|duration: \d|easing: "/

  test "no movement is timed by hand" do
    paths = FILES.flat_map { |pattern| Rails.root.glob(pattern) }
    assert_operator paths.size, :>, 20

    found = paths.flat_map do |path|
      path.each_line.with_index(1).filter_map do |line, number|
        "#{path.relative_path_from(Rails.root)}:#{number}" if line.match?(BY_HAND)
      end
    end
    assert_empty found, "use the tokens of family/DESIGN.md"
  end

  test "every token the scripts ask for is in the styles" do
    styles = Rails.root.join("app/assets/tailwind/sure-design-system/_generated.css").read
    names = Rails.root.glob("app/javascript/utils/*motion*.js").flat_map { |path| path.read.scan(/"(--[\w-]+)"/) }.flatten.uniq

    assert_operator names.size, :>=, 10
    assert_empty names.reject { |name| styles.include?("#{name}:") }
  end
end
