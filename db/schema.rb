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

ActiveRecord::Schema[8.1].define(version: 2026_12_25_140000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "postgis"

  create_table "beaches", force: :cascade do |t|
    t.string "osm_type", null: false
    t.bigint "osm_id", null: false
    t.string "name"
    t.string "surface"
    t.geography "geom", limit: {srid: 4326, type: "st_polygon", geographic: true}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "seen_at"
    t.index ["geom"], name: "index_beaches_on_geom", using: :gist
    t.index ["osm_type", "osm_id"], name: "index_beaches_on_osm_type_and_osm_id", unique: true
  end

  create_table "destinations", force: :cascade do |t|
    t.string "name", null: false
    t.string "slug", null: false
    t.string "country_code", limit: 2, null: false
    t.string "sea_name"
    t.text "summary"
    t.geography "area", limit: {srid: 4326, type: "st_polygon", geographic: true}, null: false
    t.geography "center", limit: {srid: 4326, type: "st_point", geographic: true}, null: false
    t.integer "zoom", default: 12, null: false
    t.integer "position", default: 0, null: false
    t.boolean "published", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["area"], name: "index_destinations_on_area", using: :gist
    t.index ["slug"], name: "index_destinations_on_slug", unique: true
  end

  create_table "import_runs", force: :cascade do |t|
    t.bigint "destination_id", null: false
    t.string "source", default: "osm", null: false
    t.string "status", default: "queued", null: false
    t.string "step"
    t.integer "steps_done", default: 0, null: false
    t.integer "steps_total"
    t.integer "attempts", default: 0, null: false
    t.jsonb "counts", default: {}, null: false
    t.text "error"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["destination_id", "created_at"], name: "index_import_runs_on_destination_id_and_created_at"
    t.index ["status"], name: "index_import_runs_on_status"
  end

  create_table "listings", force: :cascade do |t|
    t.bigint "property_id", null: false
    t.string "provider", null: false
    t.string "url", null: false
    t.string "external_id"
    t.geography "reported_lonlat", limit: {srid: 4326, type: "st_point", geographic: true}
    t.boolean "claims_beachfront"
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "generator"
    t.datetime "confirmed_at"
    t.string "ota_status", default: "unreviewed", null: false
    t.string "ota_hotel_id"
    t.string "canonical_url"
    t.string "candidate_hotel_id"
    t.string "candidate_url"
    t.decimal "confidence", precision: 3, scale: 2
    t.string "match_source"
    t.text "evidence"
    t.string "matched_name"
    t.integer "distance_m"
    t.string "confirmed_by"
    t.datetime "checked_at"
    t.integer "check_attempts", default: 0, null: false
    t.datetime "next_check_at"
    t.text "last_error"
    t.string "name_snapshot"
    t.float "lat_snapshot"
    t.float "lng_snapshot"
    t.index ["ota_status"], name: "index_listings_on_ota_status"
    t.index ["property_id", "provider"], name: "index_listings_on_property_id_and_provider", unique: true
    t.index ["property_id"], name: "index_listings_on_property_id"
  end

  create_table "outbound_clicks", force: :cascade do |t|
    t.bigint "listing_id"
    t.bigint "property_id"
    t.string "provider", null: false
    t.date "check_in"
    t.date "check_out"
    t.integer "adults"
    t.string "source_path"
    t.datetime "created_at", null: false
    t.integer "children"
    t.boolean "marked"
    t.index ["created_at"], name: "index_outbound_clicks_on_created_at"
    t.index ["listing_id"], name: "index_outbound_clicks_on_listing_id"
    t.index ["property_id"], name: "index_outbound_clicks_on_property_id"
  end

  create_table "page_views", force: :cascade do |t|
    t.datetime "occurred_at", null: false
    t.string "path", null: false
    t.string "referrer_host"
    t.string "utm_source"
    t.string "utm_medium"
    t.string "utm_campaign"
    t.string "country", limit: 2
    t.string "device"
    t.string "visitor_hash", null: false
    t.index ["occurred_at"], name: "index_page_views_on_occurred_at"
    t.index ["path", "occurred_at"], name: "index_page_views_on_path_and_occurred_at"
  end

  create_table "price_quotes", force: :cascade do |t|
    t.bigint "listing_id", null: false
    t.date "check_in", null: false
    t.date "check_out", null: false
    t.integer "adults", null: false
    t.integer "total_cents", null: false
    t.string "currency", limit: 3, default: "EUR", null: false
    t.string "source", null: false
    t.datetime "fetched_at", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "child_ages", default: [], null: false, array: true
    t.index ["expires_at"], name: "index_price_quotes_on_expires_at"
    t.index ["listing_id", "check_in", "check_out", "adults", "child_ages"], name: "index_price_quotes_on_listing_and_stay", unique: true
  end

  create_table "properties", force: :cascade do |t|
    t.bigint "destination_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.string "kind", default: "hotel", null: false
    t.integer "stars"
    t.string "address"
    t.string "website"
    t.string "osm_type"
    t.bigint "osm_id"
    t.geography "lonlat", limit: {srid: 4326, type: "st_point", geographic: true}, null: false
    t.geography "footprint", limit: {srid: 4326, type: "geometry", geographic: true}
    t.integer "coord_mismatch_m"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "osm_missing_since"
    t.datetime "hidden_at"
    t.datetime "reviewed_at"
    t.datetime "website_checked_at"
    t.string "website_status"
    t.integer "website_failures", default: 0, null: false
    t.datetime "website_broken_at"
    t.jsonb "osm_tags"
    t.datetime "osm_timestamp"
    t.integer "osm_version"
    t.string "non_lodging_tag"
    t.bigint "duplicate_of_id"
    t.string "local_name"
    t.index ["destination_id"], name: "index_properties_on_destination_id"
    t.index ["duplicate_of_id"], name: "index_properties_on_duplicate_of_id", where: "(duplicate_of_id IS NOT NULL)"
    t.index ["footprint"], name: "index_properties_on_footprint", using: :gist
    t.index ["lonlat"], name: "index_properties_on_lonlat", using: :gist
    t.index ["osm_type", "osm_id"], name: "index_properties_on_osm_type_and_osm_id", unique: true, where: "(osm_id IS NOT NULL)"
    t.index ["slug"], name: "index_properties_on_slug", unique: true
  end

  create_table "road_segments", force: :cascade do |t|
    t.bigint "osm_id", null: false
    t.string "category", null: false
    t.string "highway"
    t.string "name"
    t.geography "geom", limit: {srid: 4326, type: "line_string", geographic: true}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "seen_at"
    t.index ["geom"], name: "index_road_segments_on_geom", using: :gist
    t.index ["osm_id"], name: "index_road_segments_on_osm_id", unique: true
  end

  create_table "verifications", force: :cascade do |t|
    t.bigint "property_id", null: false
    t.string "type", null: false
    t.string "subject", default: "", null: false
    t.string "category", default: "unknown", null: false
    t.integer "distance_m"
    t.jsonb "evidence", default: {}, null: false
    t.datetime "measured_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["property_id", "type", "subject"], name: "index_verifications_on_property_id_and_type_and_subject", unique: true
    t.index ["type", "category"], name: "index_verifications_on_type_and_category"
  end

  create_table "water_features", force: :cascade do |t|
    t.string "osm_type", null: false
    t.bigint "osm_id", null: false
    t.string "kind", null: false
    t.string "name"
    t.geography "geom", limit: {srid: 4326, type: "geometry", geographic: true}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "seen_at"
    t.index ["geom"], name: "index_water_features_on_geom", using: :gist
    t.index ["osm_type", "osm_id"], name: "index_water_features_on_osm_type_and_osm_id", unique: true
  end

  add_foreign_key "import_runs", "destinations", on_delete: :cascade
  add_foreign_key "listings", "properties", on_delete: :cascade
  add_foreign_key "outbound_clicks", "listings", on_delete: :nullify
  add_foreign_key "outbound_clicks", "properties", on_delete: :nullify
  add_foreign_key "price_quotes", "listings", on_delete: :cascade
  add_foreign_key "properties", "destinations"
  add_foreign_key "properties", "properties", column: "duplicate_of_id", on_delete: :nullify
  add_foreign_key "verifications", "properties", on_delete: :cascade
end
