require "test_helper"

class AssetCacheControlTest < ActiveSupport::TestCase
  YEAR = "public, max-age=31536000, immutable"

  test "files named by their content are kept for a year" do
    assert_equal YEAR, cache_control("/assets/application-1a2b3c4d.js")
    assert_equal YEAR, cache_control("/assets/controllers/theme_controller-1a2b3c4d.js")
    assert_equal YEAR, cache_control("/assets/tailwind-1a2b3c4d.css", status: 304)
  end

  test "files that keep their address when they change are left alone" do
    assert_nil cache_control("/offline.html")
    assert_nil cache_control("/assets/application.js")
    assert_nil cache_control("/assets/.manifest.json")
    assert_nil cache_control("/transactions")
  end

  test "a missing file is not kept" do
    assert_nil cache_control("/assets/application-1a2b3c4d.js", status: 404)
  end

  test "every asset of the app is covered" do
    names = Rails.application.assets.load_path.assets.map { |asset| "/assets/#{asset.digested_path}" }

    assert_empty names.grep_v(AssetCacheControl::DIGESTED_ASSET)
  end

  test "it is in the app's stack, around the file server" do
    stack = Rails.application.middleware.map(&:klass)

    assert_operator stack.index(AssetCacheControl), :<, stack.index(ActionDispatch::Static)
  end

  private
    def cache_control(path, status: 200)
      app = ->(_env) { [ status, {}, [] ] }
      AssetCacheControl.new(app).call("PATH_INFO" => path)[1]["cache-control"]
    end
end
