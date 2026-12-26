class Oauth::AuthorizationsController < Doorkeeper::AuthorizationsController
  # The initializer lifts this check from all of Doorkeeper, for clients without a session. Consent is
  # given by a signed-in person on our own page, so it must come from that page.
  protect_from_forgery with: :exception, only: :create

  before_action :default_mcp_scope, only: [ :new, :create ]

  private

    def default_mcp_scope
      return if params[:scope].present?

      application = Doorkeeper::Application.find_by(uid: params[:client_id])
      params[:scope] = "read_write" if application&.scopes.to_s.split == [ "read_write" ]
    end
end
