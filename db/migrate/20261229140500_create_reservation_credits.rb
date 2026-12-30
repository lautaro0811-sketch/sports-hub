class CreateReservationCredits < ActiveRecord::Migration[8.1]
  def change
    add_column :reservations, :reprogrammed_from_reservation_id, :integer

    create_table :reservation_credits do |t|
      t.integer :user_id, null: false
      t.integer :origin_reservation_id, null: false
      t.integer :destination_reservation_id
      t.decimal :amount, precision: 10, scale: 2, null: false
      t.integer :status, default: 0, null: false
      t.datetime :generated_at, null: false
      t.datetime :used_at
      t.integer :generated_by_user_id
      t.integer :used_by_user_id
      t.timestamps
    end

    add_index :reservation_credits, :user_id
    add_index :reservation_credits, :origin_reservation_id, unique: true
    add_index :reservation_credits, :destination_reservation_id, unique: true
    add_index :reservation_credits, :status
    add_index :reservations, :reprogrammed_from_reservation_id

    add_foreign_key :reservations, :reservations,
                    column: :reprogrammed_from_reservation_id
    add_foreign_key :reservation_credits, :users
    add_foreign_key :reservation_credits, :reservations,
                    column: :origin_reservation_id
    add_foreign_key :reservation_credits, :reservations,
                    column: :destination_reservation_id
    add_foreign_key :reservation_credits, :users,
                    column: :generated_by_user_id
    add_foreign_key :reservation_credits, :users,
                    column: :used_by_user_id
  end
end
