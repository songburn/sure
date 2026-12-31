# What the phones of the family have sent (PhoneMessage), as it came.
class CreatePhoneMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :phone_messages, id: :uuid do |t|
      t.references :user, type: :uuid, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :entry, type: :uuid, foreign_key: { on_delete: :nullify }
      t.string :source, null: false
      t.jsonb :content, null: false
      t.string :status, null: false, default: "received"
      t.text :reply
      t.datetime :settled_at
      t.timestamps

      t.index [ :user_id, :created_at ]
    end
  end
end
