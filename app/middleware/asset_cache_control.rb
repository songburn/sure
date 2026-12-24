# Lets browsers and Cloudflare keep the app's scripts, styles and fonts for a year.
# Their names carry a digest of the content, so a new version is a new address.
#
# public_file_server.headers would give the same header to everything under public/,
# also to files whose address stays the same: icons, offline.html, the 404 page.
class AssetCacheControl
  DIGESTED_ASSET = %r{\A/assets/.+-[0-9a-f]{7,128}\.\w+(\.\w+)*\z}
  FOUND = [ 200, 206, 304 ].freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    status, headers, body = @app.call(env)
    if FOUND.include?(status) && DIGESTED_ASSET.match?(env["PATH_INFO"])
      headers["cache-control"] = "public, max-age=31536000, immutable"
    end

    [ status, headers, body ]
  end
end
