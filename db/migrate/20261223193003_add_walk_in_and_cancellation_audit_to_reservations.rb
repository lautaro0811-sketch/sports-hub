class AddWalkInAndCancellationAuditToReservations < ActiveRecord::Migration[8.1]
  def change
    change_column_null :reservations, :user_id, true

    add_column :reservations, :contact_name, :string
    add_column :reservations, :contact_phone, :string
    add_reference :reservations, :created_by_user, null: true, foreign_key: { to_table: :users }
    add_reference :reservations, :cancelled_by_user, null: true, foreign_key: { to_table: :users }
    add_column :reservations, :cancelled_at, :datetime
    add_column :reservations, :cancellation_reason, :text
    add_column :reservations, :cancellation_deadline_override, :boolean, default: false, null: false
  end
end
