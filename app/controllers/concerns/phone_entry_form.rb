# A new operation entered on a phone has a form of its own (`phone_entries/`): the amount first, then
# a tap on a category; everything else, the name too, may be left out. The page of operations carries
# that form ready, because a phone shows the keyboard only for a field focused during the tap itself.
# What the form can open without, all the categories and «More», comes after the page: it is most of
# the form and seldom changes (utils/phone_entry_rest.js).
module PhoneEntryForm
  extend ActiveSupport::Concern

  PHONE = /iPhone|Android.+Mobile/

  included do
    helper_method :phone?

    before_action(only: %i[new create]) { request.variant = :phone if phone? }
    before_action :name_phone_entry, only: :create, if: :phone?
    before_action :prepare_phone_entry, only: :index, if: :phone?
  end

  private
    def phone?
      request.user_agent.to_s.match?(PHONE)
    end

    def name_phone_entry
      entry = params[:entry]
      return if entry.blank? || entry[:name].present?

      chosen = entry[:entryable_attributes] || {}
      category = Current.family.categories.find_by(id: chosen[:category_id].presence)
      merchant = Current.family.available_merchants_for(Current.user).find_by(id: chosen[:merchant_id].presence)

      @unnamed = true
      entry[:name] = [ category&.display_name, merchant&.name ].compact.join(" - ").presence ||
        t("phone_entries.unnamed.#{entry[:nature] == "inflow" ? "inflow" : "outflow"}")
    end

    def prepare_phone_entry
      return if turbo_frame_request?

      @phone_entry = Current.family.entries.new(
        currency: Trip.for(Current.user)&.currency || Current.family.currency,
        entryable: Transaction.new
      )
      # Without an account of its own «More» stands open, so there is nothing to put off.
      @phone_entry_deferred = Current.user.default_account_for_transactions.present?

      if @phone_entry_deferred
        @account_currencies = accessible_accounts.pluck(:id, :currency).to_h
      else
        set_new_transaction_form_options
      end
    end
end
