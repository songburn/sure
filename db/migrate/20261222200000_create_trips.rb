# A trip is a tag with dates: the tag marks the transactions, this row says when, who and
# in which currency. Deleting the tag, by whatever path, takes the trip with it.
class CreateTrips < ActiveRecord::Migration[8.1]
  def change
    create_table :trips, id: :uuid do |t|
      t.references :family, null: false, type: :uuid, foreign_key: { on_delete: :cascade }
      t.references :tag, null: false, type: :uuid, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :traveler, type: :uuid, foreign_key: { to_table: :users, on_delete: :nullify }
      t.date :starts_on, null: false
      t.date :ends_on, null: false
      t.string :currency
      t.timestamps
    end

    add_check_constraint :trips, "ends_on >= starts_on", name: "trips_dates_in_order"
  end
end
