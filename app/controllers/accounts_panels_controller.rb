# The accounts over the page on a phone, asked for when they are opened.
class AccountsPanelsController < ApplicationController
  def show
    @sidebar_active_account_id = params[:account_id]
    render layout: false
  end
end
