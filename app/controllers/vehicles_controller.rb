class VehiclesController < ApplicationController
  include AccountableResource

  helper_method :purchase_sources

  # On a phone a vehicle has the window of an operation, vehicles/_phone.
  before_action(only: %i[new create edit update]) { request.variant = :phone if phone? && !@account&.linked? }

  permitted_accountable_attributes(
    :id, :make, :model, :year, :mileage_value, :mileage_unit,
    :initial_balance, :initial_balance_shown, :purchase_date,
    :current_value, :depreciation_rate, :purchase_source
  )

  private
    # On create the purchase is booked once the account has its price, see finish_creating.
    def account_params
      @vehicle_params ||= super.tap do |attributes|
        next unless (vehicle = attributes[:accountable_attributes])

        source = purchase_sources.find(vehicle[:purchase_source]) if vehicle[:purchase_source].present?
        action_name == "create" ? prepare_new(attributes, vehicle, source) : vehicle[:purchase_source] = source
      end
    end

    # The form of a new vehicle asks for its price, and for what it is worth now only when that
    # differs: Account.create_and_sync takes the two as the opening and the current balance.
    def prepare_new(attributes, vehicle, source)
      @purchase_source = source
      vehicle.delete(:purchase_source)
      attributes[:opening_balance_date] = vehicle.delete(:purchase_date) if vehicle[:purchase_date].present?
      return if vehicle[:current_value].blank?

      vehicle[:initial_balance] = attributes[:balance]
      attributes[:balance] = vehicle[:current_value]
    end

    # The form is shown again from this account, so the error has to come with it.
    def finish_creating(account)
      return if @purchase_source.nil?

      account.vehicle.purchase.book!(@purchase_source)
    rescue ActiveRecord::RecordInvalid => error
      account.vehicle.purchase_source = @purchase_source
      account.errors.add(:base, error.record.errors.full_messages.to_sentence)
      raise ActiveRecord::RecordInvalid.new(account)
    end

    def purchase_sources
      @purchase_sources ||= Vehicle::PurchaseSources.new(Current.user, @account&.vehicle || Vehicle.new)
    end
end
