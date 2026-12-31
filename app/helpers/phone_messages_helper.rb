module PhoneMessagesHelper
  def phone_message_tone(message)
    case message.status
    when "recorded" then :success
    when "refused", "failed", "received" then :error
    when "blik" then message.settled_at ? :neutral : :warning
    else :neutral
    end
  end
end
