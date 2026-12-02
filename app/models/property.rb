class Property < ApplicationRecord
  include Sluggable

  KINDS = %w[hotel resort apartment guest_house hostel motel villa chalet camp_site].freeze
  WEBSITE_FORMAT = %r{\Ahttps?://[^\s]+\z}i

  belongs_to :destination
  belongs_to :duplicate_of, class_name: "Property", optional: true
  has_many :verifications, dependent: :destroy
  has_one :waterfront, class_name: "Verifications::Waterfront", inverse_of: :property
  has_many :listings, dependent: :destroy
  has_many :active_listings, -> { active }, class_name: "Listing", inverse_of: :property
  has_many :price_quotes, through: :active_listings

  enum :kind, KINDS.index_by(&:itself), validate: true

  attribute :latitude, :float
  attribute :longitude, :float

  before_validation :build_lonlat_from_coordinates, if: :coordinates_entered?
  before_save :forget_website_check, if: :will_save_change_to_website?
  after_initialize :load_coordinates, if: -> { has_attribute?(:lonlat) && lonlat.present? && latitude.nil? }

  validates :name, :lonlat, presence: true
  validates :stars, numericality: { only_integer: true, in: 1..5 }, allow_nil: true
  validates :latitude, numericality: { in: -90..90 }, allow_nil: true
  validates :longitude, numericality: { in: -180..180 }, allow_nil: true
  validates :website, format: { with: WEBSITE_FORMAT }, allow_blank: true

  after_update :invalidate_ota_links, if: -> { saved_change_to_name? || saved_change_to_lonlat? }
  after_commit :enqueue_classification, on: %i[create update], if: :geometry_changed?

  # Shown on the site: measured on the waterfront and inside its destination's
  # area, unless an admin hid it, OSM no longer has it, its kind is kept off
  # the site (config/listing.yml), it repeats another property
  # (duplicate_of_id), or OSM says it is mainly something else
  # (non_lodging_tag) and no admin has approved it.
  scope :published, -> {
    where(hidden_at: nil, osm_missing_since: nil, duplicate_of_id: nil)
      .where("properties.non_lodging_tag IS NULL OR properties.reviewed_at IS NOT NULL")
      .where.not(kind: excluded_kinds)
      .in_destination_area
      .where(Verifications::Waterfront.listed.where("verifications.property_id = properties.id").arel.exists)
  }
  # Inside its destination's area. One outside it (assigned before the area
  # was narrowed, or moved by an admin) stays in admin but is not listed.
  scope :in_destination_area, -> { where(destination_area_condition.exists) }
  scope :outside_destination_area, -> { where.not(destination_area_condition.exists) }
  scope :hidden, -> { where.not(hidden_at: nil) }

  # Best waterfront first, then the shortest measured distance. Unmeasured
  # properties come last.
  scope :by_waterfront, -> { left_joins(:waterfront).order(*waterfront_sort_key.map { |sql| Arel.sql(sql) }) }

  # Properties that an OTA labels beachfront although our measurement does not
  # support it.
  scope :beachfront_claim_conflicts, -> {
    joins(:waterfront)
      .where(id: Listing.where(claims_beachfront: true).select(:property_id))
      .where(verifications: { category: %w[not_waterfront walkable] })
  }

  # The last OSM import no longer found it (see Osm::Importers::Accommodations).
  scope :missing_from_osm, -> { where.not(osm_missing_since: nil) }
  # Kept off the site until an admin looks: mainly something else, or the
  # same place mapped twice.
  scope :needing_review, -> {
    where(osm_missing_since: nil, hidden_at: nil)
      .where("(properties.non_lodging_tag IS NOT NULL AND properties.reviewed_at IS NULL) OR properties.duplicate_of_id IS NOT NULL")
  }
  scope :with_website, -> { where.not(website: [ nil, "" ]) }
  scope :with_broken_website, -> { with_website.where.not(website_broken_at: nil) }

  scope :with_coordinate_mismatch, -> {
    where("properties.coord_mismatch_m > ?", Waterfront.config.fetch(:coordinate_mismatch_m))
  }

  # Kinds kept off the public site (config/listing.yml, excluded_kinds).
  # Such properties are still imported, measured and shown in admin.
  def self.excluded_kinds
    @excluded_kinds ||= begin
      kinds = Array(Rails.application.config_for(:listing)[:excluded_kinds]).map(&:to_s)
      unknown = kinds - KINDS
      raise ArgumentError, "config/listing.yml: unknown excluded_kinds #{unknown.join(', ')}" if unknown.any?
      kinds.freeze
    end
  end

  def self.destination_area_condition
    Destination.where("destinations.id = properties.destination_id")
               .where(Destination.covers_sql("properties.lonlat")).arel
  end

  # The kinds the public site shows, for its filters.
  def self.public_kinds
    KINDS - excluded_kinds
  end

  # The by_waterfront order as SQL expressions without NULLs (so rows can be
  # compared), ending with the id so the order is total.
  def self.waterfront_sort_key
    @waterfront_sort_key ||= [
      sanitize_sql_array([ "COALESCE(array_position(ARRAY[?]::varchar[], verifications.category), 99)",
                           Verifications::Waterfront::CATEGORIES ]),
      "COALESCE(verifications.distance_m, 2147483647)",
      "properties.name",
      "properties.id"
    ].freeze
  end

  # The properties just before and after this one in by_waterfront order
  # within scope. Works when this one is no longer in scope, for example right
  # after it was hidden from the "On the site" view.
  def neighbors_in(scope)
    key_sql = self.class.waterfront_sort_key.map { |sql| Arel.sql(sql) }
    key = Property.left_joins(:waterfront).where(id:).pick(*key_sql)
    row = Arel::Nodes::Grouping.new(key_sql)
    values = Arel::Nodes::Grouping.new(key.map { |value| Arel::Nodes.build_quoted(value) })
    scope = scope.left_joins(:waterfront)
    before = scope.where(Arel::Nodes::LessThan.new(row, values))
    after = scope.where(Arel::Nodes::GreaterThan.new(row, values))

    { previous: before.reorder(*key_sql.map(&:desc)).first, following: after.reorder(*key_sql).first,
      position: (before.count + 1 if scope.exists?(id)), total: scope.count }
  end

  def listed?
    persisted? && self.class.published.exists?(id)
  end

  def outside_destination_area?
    persisted? && self.class.outside_destination_area.exists?(id)
  end

  def excluded_kind?
    self.class.excluded_kinds.include?(kind)
  end

  # OSM says it is mainly something else, and no admin has approved it.
  def non_lodging?
    non_lodging_tag.present? && !reviewed?
  end

  def hidden?
    hidden_at.present?
  end

  # An admin has edited or hidden it, so imports must not move it or
  # overwrite what was entered.
  def reviewed?
    reviewed_at.present?
  end

  def lonlat=(value)
    super
    load_coordinates if lonlat
  end

  # The "Official website" link is shown unless the weekly check found that it
  # leads nowhere (Websites::Checker).
  def website_link?
    website.present? && website_broken_at.nil?
  end

  def coordinate_mismatch?
    coord_mismatch_m.to_i > Waterfront.config.fetch(:coordinate_mismatch_m)
  end

  private

  def coordinates_entered?
    (attribute_changed?(:latitude) || attribute_changed?(:longitude)) && latitude.present? && longitude.present?
  end

  def build_lonlat_from_coordinates
    point = Geo.point(lon: longitude, lat: latitude)
    self.lonlat = point unless lonlat && lonlat.x == point.x && lonlat.y == point.y
  end

  def load_coordinates
    self.latitude = lonlat.y
    self.longitude = lonlat.x
    clear_attribute_changes(%i[latitude longitude])
  end

  def geometry_changed?
    saved_change_to_lonlat? || saved_change_to_footprint?
  end

  # A new address is checked afresh.
  def forget_website_check
    self.website_checked_at = self.website_status = self.website_broken_at = nil
    self.website_failures = 0
  end

  # A booking-site match was made for the old name or position.
  def invalidate_ota_links
    OtaLinks::Invalidation.new(self, previous_name: name_before_last_save, previous_point: lonlat_before_last_save).call
  end

  def enqueue_classification
    ClassifyPropertyJob.perform_later(id)
  end
end
