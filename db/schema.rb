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

ActiveRecord::Schema[8.1].define(version: 2027_01_02_150000) do
  create_table "activity_types", force: :cascade do |t|
    t.string "code", null: false
    t.string "name", null: false
    t.string "unit", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["code"], name: "index_activity_types_on_code", unique: true
    t.index ["name"], name: "index_activity_types_on_name", unique: true
  end

  create_table "connections", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "provider", null: false
    t.string "uid", null: false
    t.text "access_token", null: false
    t.text "refresh_token", null: false
    t.datetime "expires_at", null: false
    t.string "scope"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["provider", "uid"], name: "index_connections_on_provider_and_uid", unique: true
    t.index ["user_id", "provider"], name: "index_connections_on_user_id_and_provider", unique: true
  end

  create_table "goals", force: :cascade do |t|
    t.integer "user_id", null: false
    t.date "starts_on", null: false
    t.date "ends_on", null: false
    t.decimal "target", precision: 6, scale: 2, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "activity_type_id", null: false
    t.decimal "target_cot", precision: 6, scale: 2
    t.index ["activity_type_id"], name: "index_goals_on_activity_type_id"
    t.index ["user_id", "starts_on", "ends_on", "activity_type_id"], name: "index_goals_on_user_period_and_activity_type", unique: true
  end

  create_table "missed_goals", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "activity_type_id", null: false
    t.date "week_starts_on", null: false
    t.string "deadline_type", null: false
    t.decimal "target", precision: 6, scale: 2, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["activity_type_id"], name: "index_missed_goals_on_activity_type_id"
    t.index ["user_id", "week_starts_on", "activity_type_id", "deadline_type"], name: "index_missed_goals_on_user_week_activity_type_and_deadline", unique: true
  end

  create_table "provider_activity_types", force: :cascade do |t|
    t.integer "activity_type_id", null: false
    t.string "provider", null: false
    t.string "provider_type", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["activity_type_id"], name: "index_provider_activity_types_on_activity_type_id"
    t.index ["provider", "provider_type"], name: "index_provider_activity_types_on_provider_and_provider_type", unique: true
  end

  create_table "sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email_address"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "uid", null: false
    t.string "provider", null: false
    t.string "name"
    t.string "image_url"
    t.index ["email_address"], name: "index_users_on_email_address"
    t.index ["provider", "uid"], name: "index_users_on_provider_and_uid", unique: true
  end

  create_table "weekly_totals", force: :cascade do |t|
    t.integer "connection_id", null: false
    t.date "week_starts_on", null: false
    t.json "totals", null: false
    t.datetime "fetched_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["connection_id", "week_starts_on"], name: "index_weekly_totals_on_connection_id_and_week_starts_on", unique: true
  end

  add_foreign_key "connections", "users"
  add_foreign_key "goals", "activity_types"
  add_foreign_key "goals", "users"
  add_foreign_key "missed_goals", "activity_types"
  add_foreign_key "missed_goals", "users"
  add_foreign_key "provider_activity_types", "activity_types"
  add_foreign_key "sessions", "users"
  add_foreign_key "weekly_totals", "connections", on_delete: :cascade
end
