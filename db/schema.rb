# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_29_210300) do
  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "courts", force: :cascade do |t|
    t.string "name"
    t.string "surface_type"
    t.boolean "is_active"
    t.integer "sports_complex_id", null: false
    t.integer "sport_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "base_price", precision: 10, scale: 2, default: "0.0", null: false
    t.integer "pricing_scheme_id"
    t.index ["pricing_scheme_id"], name: "index_courts_on_pricing_scheme_id"
    t.index ["sport_id"], name: "index_courts_on_sport_id"
    t.index ["sports_complex_id"], name: "index_courts_on_sports_complex_id"
  end

  create_table "payments", force: :cascade do |t|
    t.integer "reservation_id", null: false
    t.integer "collected_by_user_id"
    t.decimal "amount", precision: 10, scale: 2, null: false
    t.integer "kind", default: 0, null: false
    t.integer "payment_method", default: 0, null: false
    t.datetime "paid_at", null: false
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["collected_by_user_id"], name: "index_payments_on_collected_by_user_id"
    t.index ["reservation_id", "kind"], name: "index_payments_on_reservation_id_and_kind"
    t.index ["reservation_id"], name: "index_payments_on_reservation_id"
  end

  create_table "pricing_rules", force: :cascade do |t|
    t.integer "pricing_scheme_id", null: false
    t.integer "day_of_week", null: false
    t.time "start_time", null: false
    t.time "end_time", null: false
    t.decimal "multiplier", precision: 4, scale: 2, default: "1.0", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["pricing_scheme_id", "day_of_week"], name: "index_pricing_rules_on_pricing_scheme_id_and_day_of_week"
    t.index ["pricing_scheme_id"], name: "index_pricing_rules_on_pricing_scheme_id"
  end

  create_table "pricing_schemes", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "reservation_credits", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "origin_reservation_id", null: false
    t.integer "destination_reservation_id"
    t.decimal "amount", precision: 10, scale: 2, null: false
    t.integer "status", default: 0, null: false
    t.datetime "generated_at", null: false
    t.datetime "used_at"
    t.integer "generated_by_user_id"
    t.integer "used_by_user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["destination_reservation_id"], name: "index_reservation_credits_on_destination_reservation_id", unique: true
    t.index ["origin_reservation_id"], name: "index_reservation_credits_on_origin_reservation_id", unique: true
    t.index ["status"], name: "index_reservation_credits_on_status"
    t.index ["user_id"], name: "index_reservation_credits_on_user_id"
  end

  create_table "reservations", force: :cascade do |t|
    t.date "reservation_date"
    t.time "start_time"
    t.time "end_time"
    t.decimal "total_price"
    t.integer "status"
    t.integer "court_id", null: false
    t.integer "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "payment_status", default: 0, null: false
    t.decimal "deposit_amount", precision: 10, scale: 2
    t.datetime "deposit_paid_at"
    t.string "contact_name"
    t.string "contact_phone"
    t.integer "created_by_user_id"
    t.integer "cancelled_by_user_id"
    t.datetime "cancelled_at"
    t.text "cancellation_reason"
    t.boolean "cancellation_deadline_override", default: false, null: false
    t.integer "updated_by_user_id"
    t.integer "reprogrammed_from_reservation_id"
    t.index ["cancelled_by_user_id"], name: "index_reservations_on_cancelled_by_user_id"
    t.index ["court_id"], name: "index_reservations_on_court_id"
    t.index ["created_by_user_id"], name: "index_reservations_on_created_by_user_id"
    t.index ["reprogrammed_from_reservation_id"], name: "index_reservations_on_reprogrammed_from_reservation_id"
    t.index ["updated_by_user_id"], name: "index_reservations_on_updated_by_user_id"
    t.index ["user_id"], name: "index_reservations_on_user_id"
  end

  create_table "sports", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_sports_on_name", unique: true
  end

  create_table "sports_complexes", force: :cascade do |t|
    t.string "name"
    t.string "address"
    t.string "city"
    t.string "phone"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "default_pricing_scheme_id"
    t.index ["default_pricing_scheme_id"], name: "index_sports_complexes_on_default_pricing_scheme_id"
  end

  create_table "time_slots", force: :cascade do |t|
    t.integer "day_of_week"
    t.time "start_time"
    t.time "end_time"
    t.decimal "price"
    t.integer "court_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.decimal "price_multiplier", precision: 4, scale: 2, default: "1.0", null: false
    t.index ["court_id"], name: "index_time_slots_on_court_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "name"
    t.string "email"
    t.string "password_digest"
    t.string "phone"
    t.integer "role", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "sports_complex_id"
    t.boolean "active", default: true, null: false
    t.integer "token_version", default: 0, null: false
    t.index ["active"], name: "index_users_on_active"
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["sports_complex_id"], name: "index_users_on_sports_complex_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "courts", "pricing_schemes"
  add_foreign_key "courts", "sports"
  add_foreign_key "courts", "sports_complexes"
  add_foreign_key "payments", "reservations"
  add_foreign_key "payments", "users", column: "collected_by_user_id"
  add_foreign_key "pricing_rules", "pricing_schemes", on_delete: :cascade
  add_foreign_key "reservation_credits", "reservations", column: "destination_reservation_id"
  add_foreign_key "reservation_credits", "reservations", column: "origin_reservation_id"
  add_foreign_key "reservation_credits", "users"
  add_foreign_key "reservation_credits", "users", column: "generated_by_user_id"
  add_foreign_key "reservation_credits", "users", column: "used_by_user_id"
  add_foreign_key "reservations", "courts"
  add_foreign_key "reservations", "reservations", column: "reprogrammed_from_reservation_id"
  add_foreign_key "reservations", "users"
  add_foreign_key "reservations", "users", column: "cancelled_by_user_id"
  add_foreign_key "reservations", "users", column: "created_by_user_id"
  add_foreign_key "reservations", "users", column: "updated_by_user_id"
  add_foreign_key "sports_complexes", "pricing_schemes", column: "default_pricing_scheme_id"
  add_foreign_key "time_slots", "courts"
  add_foreign_key "users", "sports_complexes"

  execute <<~SQL
    CREATE TRIGGER IF NOT EXISTS payments_immutable_update
    BEFORE UPDATE ON payments
    BEGIN
      SELECT RAISE(ABORT, 'payments are immutable');
    END;
  SQL

  execute <<~SQL
    CREATE TRIGGER IF NOT EXISTS payments_immutable_delete
    BEFORE DELETE ON payments
    BEGIN
      SELECT RAISE(ABORT, 'payments are immutable');
    END;
  SQL

  execute <<~SQL
    CREATE TRIGGER IF NOT EXISTS reservations_overlap_insert
    BEFORE INSERT ON reservations
    WHEN NEW.status IS NOT 2
      AND EXISTS (
        SELECT 1
        FROM reservations AS existing
        WHERE existing.court_id = NEW.court_id
          AND existing.reservation_date = NEW.reservation_date
          AND existing.status IS NOT 2
          AND time(existing.start_time) < time(NEW.end_time)
          AND time(existing.end_time) > time(NEW.start_time)
      )
    BEGIN
      SELECT RAISE(ABORT, 'reservation overlap');
    END;
  SQL

  execute <<~SQL
    CREATE TRIGGER IF NOT EXISTS reservations_overlap_update
    BEFORE UPDATE ON reservations
    WHEN NEW.status IS NOT 2
      AND (
        OLD.court_id IS NOT NEW.court_id
        OR OLD.reservation_date IS NOT NEW.reservation_date
        OR OLD.start_time IS NOT NEW.start_time
        OR OLD.end_time IS NOT NEW.end_time
        OR (OLD.status IS 2 AND NEW.status IS NOT 2)
      )
      AND EXISTS (
        SELECT 1
        FROM reservations AS existing
        WHERE existing.id <> NEW.id
          AND existing.court_id = NEW.court_id
          AND existing.reservation_date = NEW.reservation_date
          AND existing.status IS NOT 2
          AND time(existing.start_time) < time(NEW.end_time)
          AND time(existing.end_time) > time(NEW.start_time)
      )
    BEGIN
      SELECT RAISE(ABORT, 'reservation overlap');
    END;
  SQL
end
