# Whether a listing's booking site has this property, and its own page there
# (see Listing#ota_status). An automatic listing starts unreviewed and keeps
# opening the site's search; matched opens the property's page; missing hides
# the button. Listings an admin entered, or whose automatic link an admin
# confirmed, are matched by the admin.
class AddOtaLinksToListings < ActiveRecord::Migration[8.1]
  def up
    change_table :listings, bulk: true do |t|
      t.string :ota_status, null: false, default: "unreviewed"
      t.string :ota_hotel_id
      t.string :canonical_url
      t.string :candidate_hotel_id
      t.string :candidate_url
      t.decimal :confidence, precision: 3, scale: 2
      t.string :match_source
      t.text :evidence
      t.string :matched_name
      t.integer :distance_m
      t.string :confirmed_by
      t.datetime :checked_at
      t.integer :check_attempts, null: false, default: 0
      t.datetime :next_check_at
      t.text :last_error
      t.string :name_snapshot
      t.float :lat_snapshot
      t.float :lng_snapshot
    end
    add_index :listings, :ota_status

    execute <<~SQL
      UPDATE listings SET ota_status = 'matched', match_source = 'admin', confirmed_by = 'admin'
      WHERE generator IS NULL OR confirmed_at IS NOT NULL
    SQL
  end

  def down
    remove_index :listings, :ota_status
    change_table :listings, bulk: true do |t|
      t.remove :ota_status, :ota_hotel_id, :canonical_url, :candidate_hotel_id, :candidate_url, :confidence,
               :match_source, :evidence, :matched_name, :distance_m, :confirmed_by, :checked_at, :check_attempts,
               :next_check_at, :last_error, :name_snapshot, :lat_snapshot, :lng_snapshot
    end
  end
end
