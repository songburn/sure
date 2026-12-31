# What the phone of the signed-in person has sent to the app. Everybody sees their own.
class PhoneMessagesController < ApplicationController
  include InstantSaves

  layout "settings", only: :index

  def index
    @pagy, @messages = pagy(Current.user.phone_messages.newest_first.includes(:entry), limit: safe_per_page(30))
    @breadcrumbs = [ [ t("breadcrumbs.home"), root_path ], [ t(".title"), nil ] ]
  end

  # A payment without its amount goes from the list of operations; what the phone sent is kept.
  def destroy
    Current.user.phone_messages.unfinished.find(params[:id]).dismiss!
    redirect_back_or_to transactions_path
  end
end
