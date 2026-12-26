# A vehicle bought with money from an account (Vehicle::Purchase) and its loss of value
# (Vehicle::Depreciation).
class AddPurchaseAndDepreciationToVehicles < ActiveRecord::Migration[8.1]
  def up
    add_column :vehicles, :depreciation_rate, :decimal, precision: 5, scale: 2
    add_reference :vehicles, :purchase_transfer, type: :uuid, foreign_key: { to_table: :transfers, on_delete: :nullify }

    adopt_recorded_purchases
  end

  def down
    remove_reference :vehicles, :purchase_transfer
    remove_column :vehicles, :depreciation_rate
  end

  private
    # Until now a transfer into a vehicle took the money and left the value alone. It counts from
    # here on, so a vehicle entered at its full price next to a transfer of the same amount would be
    # worth twice as much: that transfer becomes its purchase, and the vehicle starts from nothing.
    def adopt_recorded_purchases
      execute <<~SQL.squish
        UPDATE vehicles SET purchase_transfer_id = single.transfer_id
        FROM (
          SELECT accounts.id AS account_id, accounts.accountable_id AS vehicle_id,
                 MIN(transfers.id::text)::uuid AS transfer_id, MIN(-legs.amount) AS price
          FROM transfers
          JOIN entries legs ON legs.entryable_id = transfers.inflow_transaction_id AND legs.entryable_type = 'Transaction'
          JOIN accounts ON accounts.id = legs.account_id AND accounts.accountable_type = 'Vehicle' AND accounts.currency = legs.currency
          WHERE transfers.status = 'confirmed'
          GROUP BY accounts.id, accounts.accountable_id
          HAVING COUNT(*) = 1
        ) single
        JOIN entries anchors ON anchors.account_id = single.account_id AND anchors.entryable_type = 'Valuation' AND anchors.amount = single.price
        JOIN valuations ON valuations.id = anchors.entryable_id AND valuations.kind = 'opening_anchor'
        WHERE vehicles.id = single.vehicle_id
      SQL

      execute <<~SQL.squish
        UPDATE entries anchors
        SET amount = 0, date = LEAST(anchors.date, legs.date - 1), updated_at = now()
        FROM vehicles
        JOIN accounts ON accounts.accountable_id = vehicles.id AND accounts.accountable_type = 'Vehicle'
        JOIN transfers ON transfers.id = vehicles.purchase_transfer_id
        JOIN entries legs ON legs.entryable_id = transfers.inflow_transaction_id AND legs.entryable_type = 'Transaction'
        WHERE anchors.account_id = accounts.id
          AND anchors.entryable_type = 'Valuation'
          AND anchors.entryable_id IN (SELECT id FROM valuations WHERE kind = 'opening_anchor')
      SQL
    end
end
