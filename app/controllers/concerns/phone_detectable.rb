# Pages for a phone leave out what only a wide window shows. The browser's own name decides, since the
# server does not know the width: a narrow window on a computer still gets everything.
module PhoneDetectable
  extend ActiveSupport::Concern

  PHONE = /iPhone|Android.+Mobile/

  included do
    helper_method :phone?
  end

  private
    def phone?
      request.user_agent.to_s.match?(PHONE)
    end
end
