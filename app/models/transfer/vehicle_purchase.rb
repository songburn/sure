# A transfer that bought a vehicle (Vehicle::Purchase). Unlinked or deleted, it leaves the vehicle at
# its price: the half in the vehicle's account says nothing without the other.
module Transfer::VehiclePurchase
  extend ActiveSupport::Concern

  included do
    has_one :purchased_vehicle, class_name: "Vehicle", foreign_key: :purchase_transfer_id, inverse_of: :purchase_transfer, dependent: nil

    before_destroy :forget_vehicle_purchase
    after_destroy :delete_vehicle_half
  end

  private
    def forget_vehicle_purchase
      return unless purchased_vehicle&.purchase&.recorded?

      @vehicle_half_id = inflow_transaction.entry.id
      purchased_vehicle.purchase.forget!
    end

    # Not when the transfer goes because this half is being deleted.
    def delete_vehicle_half
      return if @vehicle_half_id.nil? || destroyed_by_association&.name == :transfer_as_inflow

      Entry.find_by(id: @vehicle_half_id)&.destroy!
    end
end
