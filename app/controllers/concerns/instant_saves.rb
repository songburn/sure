# A phone shows some changes before the server answers and sends them past Turbo
# (`instant_saves.js`). Such a request needs no page back, only whether the change was made: 204, or
# 422 with what the user is to be told. The page is asked for once, when nothing is open over it.
#
# A redirect from a before_action (to the sign-in page) does not get here and stays a redirect.
module InstantSaves
  extend ActiveSupport::Concern

  included do
    after_action :answer_instant_save, if: -> { request.headers["X-Instant-Save"].present? }
  end

  private
    def answer_instant_save
      return unless response.redirect? || response.successful?

      refusal = flash[:alert]
      flash.delete(:alert)
      response.headers.delete("Location")
      response.status = refusal ? :unprocessable_entity : :no_content
      response.content_type = "text/plain"
      response.body = refusal.to_s
    end
end
