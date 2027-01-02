# frozen_string_literal: true

# Notifications of banking apps, passed on by a phone automation. As with quick entries, `message`
# is ready to be shown; it is null when there is nothing to tell the person.
class Api::V1::BankNotificationsController < Api::V1::BaseController
  # Each waiting request takes up one of the server's few threads, so not for long.
  WALLET_WAIT = 10.seconds

  before_action -> { authorize_scope!(:write) }
  # Localize resolves the locale before API authentication, when the user is unknown.
  skip_around_action :switch_locale
  around_action :switch_locale

  def create
    notification = BankNotification.new(user: current_resource_owner, wallet_wait: WALLET_WAIT, **notification_params)
    unless PhoneMessage.take("bank", notification, notification_params)
      return render_validation_error(notification.errors.full_messages.join(" "))
    end

    render_json({
      status: notification.status,
      message: notification.message,
      transaction_id: notification.entry&.entryable_id
    }, status: notification.status == :recorded ? :created : :ok)
  end

  private
    def notification_params
      params.permit(:app, :title, :body, :date).to_h.symbolize_keys
    end
end
