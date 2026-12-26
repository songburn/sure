require "test_helper"

class Oauth::AuthorizationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:family_admin)
    @application = Doorkeeper::Application.create!(
      name: "Stranger", redirect_uri: "https://client.example/callback", scopes: "read", confidential: false
    )
    ActionController::Base.allow_forgery_protection = true
  end

  teardown do
    ActionController::Base.allow_forgery_protection = false
  end

  test "consent given from another page is refused" do
    assert_no_difference "Doorkeeper::AccessGrant.count" do
      post oauth_authorization_path, params: authorization_params
    end

    assert_response :unprocessable_entity
  end

  test "consent given on our own page is accepted" do
    get oauth_authorization_path, params: authorization_params
    assert_response :success
    token = css_select("form[method=post] input[name=authenticity_token]").first["value"]

    assert_difference "Doorkeeper::AccessGrant.count", 1 do
      post oauth_authorization_path, params: authorization_params.merge(authenticity_token: token)
    end

    assert response.location.start_with?("https://client.example/callback?code=")
  end

  private
    def authorization_params
      {
        client_id: @application.uid,
        redirect_uri: @application.redirect_uri,
        response_type: "code",
        scope: "read",
        code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest("verifier"), padding: false),
        code_challenge_method: "S256"
      }
    end
end
