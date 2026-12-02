# A property's page on one booking site (OTA).
class Listing < ApplicationRecord
  belongs_to :property
  has_many :price_quotes, dependent: :delete_all
  has_many :outbound_clicks, dependent: :nullify

  # How StepsFrom made an automatic listing (see Affiliate::AutoListings);
  # nil for listings an admin entered.
  GENERATORS = %w[search stay22].freeze

  # The booking sites whose listings are checked for the property's own page
  # (the admin "Booking links" queue, OtaLinks::AuditImport).
  OTAS = %w[booking expedia agoda].freeze

  # Whether the site has this property:
  # - unreviewed: nobody has looked yet; the button opens the site's search.
  # - matched: its own page there is known (canonical_url, ota_hotel_id) and
  #   the button opens it. Listings an admin entered are matched.
  # - uncertain: a candidate (candidate_url) waits for an admin; still a search.
  # - missing: the site does not have it; no button.
  # A match remembers the name and position it was made for (name_snapshot,
  # lat_snapshot, lng_snapshot); see OtaLinks::Invalidation.
  OTA_STATUSES = %w[unreviewed matched uncertain missing].freeze
  # Where the status came from. Rows an admin set are never overwritten by
  # the audit import or the backfill.
  ADMIN_SOURCE = "admin".freeze

  enum :provider, Affiliate::Provider.keys.index_by(&:itself), validate: true
  enum :ota_status, OTA_STATUSES.index_by(&:itself), prefix: :ota, validate: true

  attribute :reported_latitude, :float
  attribute :reported_longitude, :float

  before_validation :build_reported_lonlat
  before_save :confirm_entered_listing
  after_initialize :load_reported_coordinates, if: -> { has_attribute?(:reported_lonlat) && reported_lonlat.present? && reported_latitude.nil? }

  validates :url, presence: true
  validates :provider, uniqueness: { scope: :property_id }
  validates :generator, inclusion: { in: GENERATORS }, allow_nil: true
  validate :url_is_web_address
  validate :url_belongs_to_provider

  after_commit :reclassify_property, if: :saved_change_to_reported_lonlat?

  scope :active, -> { where(active: true) }
  scope :unconfirmed, -> { where.not(ota_status: "matched") }
  scope :otas, -> { where(provider: OTAS) }
  scope :not_set_by_admin, -> { where("listings.match_source IS DISTINCT FROM ?", ADMIN_SOURCE) }
  scope :to_review, -> { where(ota_status: %w[unreviewed uncertain]) }

  # Whether unreviewed and uncertain buttons are left out for a site
  # (config.x.ota_hide_unreviewed: true, false, or per site).
  def self.hide_unreviewed?(provider)
    setting = Rails.configuration.x.ota_hide_unreviewed
    setting = setting[provider.to_sym] || setting[provider.to_s] if setting.is_a?(Hash)
    setting == true
  end

  def provider_config
    Affiliate::Provider.find(provider)
  end

  def provider_name
    provider_config&.name || provider
  end

  def automatic?
    generator.present?
  end

  # Whether the link is known to open this property's own page. Automatic
  # links find it by name and position and may land on a search instead.
  def confirmed?
    ota_matched?
  end

  # Opens the property's own page on the site (rather than a search for it).
  def direct_link?
    ota_matched? && canonical_url.present?
  end

  # Whether visitors see a button for it.
  def shown?
    return false if ota_missing?
    return true if ota_matched?

    !self.class.hide_unreviewed?(provider)
  end

  def set_by_admin?
    match_source == ADMIN_SOURCE
  end

  # The admin accepts the candidate (or the match already there), or, with no
  # candidate, an automatic link the admin opened that landed on this property.
  def confirm!(by: ADMIN_SOURCE)
    hotel_id = candidate_hotel_id.presence || ota_hotel_id
    url = candidate_url.presence || canonical_url
    url ||= OtaLinks::UrlParser.url_for(provider, hotel_id) if hotel_id.present?
    match!(hotel_id:, url:, by:)
  end

  # The admin pasted the property's page on the site. False if it is not one.
  def paste!(input, by: ADMIN_SOURCE)
    link = OtaLinks::UrlParser.parse(provider, input) or return false
    match!(hotel_id: link.hotel_id, url: link.url, by:, matched_name: nil, distance_m: nil)
    true
  end

  def mark_missing!(by: ADMIN_SOURCE)
    update!(ota_status: "missing", match_source: ADMIN_SOURCE, confirmed_by: by, confirmed_at: nil,
            ota_hotel_id: nil, canonical_url: nil, checked_at: Time.current, last_error: nil, **snapshot)
  end

  # Back to unreviewed, for the audit import or the backfill to look again.
  def reset_link!
    update!(ota_status: "unreviewed", match_source: nil, confirmed_by: nil, confirmed_at: nil, ota_hotel_id: nil,
            canonical_url: nil, candidate_hotel_id: nil, candidate_url: nil, confidence: nil, evidence: nil,
            matched_name: nil, distance_m: nil, checked_at: nil, check_attempts: 0, next_check_at: nil,
            last_error: nil, name_snapshot: nil, lat_snapshot: nil, lng_snapshot: nil)
  end

  # The property's name and position now, kept with a match or "missing".
  def snapshot
    return {} unless property

    { name_snapshot: property.name, lat_snapshot: property.latitude, lng_snapshot: property.longitude }
  end

  private

  def match!(hotel_id:, url:, by:, **details)
    update!(ota_status: "matched", ota_hotel_id: hotel_id, canonical_url: url, match_source: ADMIN_SOURCE,
            confirmed_by: by, confirmed_at: Time.current, checked_at: Time.current, last_error: nil,
            candidate_hotel_id: nil, candidate_url: nil, **details, **snapshot)
  end

  # An admin entered (or rewrote) the URL, so it is the property's page.
  def confirm_entered_listing
    return if automatic?

    self.ota_status = "matched"
    self.match_source = ADMIN_SOURCE
    self.confirmed_at ||= Time.current
  end

  def build_reported_lonlat
    return unless attribute_changed?(:reported_latitude) || attribute_changed?(:reported_longitude)

    if reported_latitude.present? && reported_longitude.present?
      self.reported_lonlat = Geo.point(lon: reported_longitude, lat: reported_latitude)
    elsif reported_latitude.blank? && reported_longitude.blank?
      self.reported_lonlat = nil
    end
  end

  def load_reported_coordinates
    self.reported_latitude = reported_lonlat.y
    self.reported_longitude = reported_lonlat.x
    clear_attribute_changes(%i[reported_latitude reported_longitude])
  end

  # Only http(s): the URL becomes a link and a redirect, and another scheme
  # (javascript:, data:) would run in the browser of whoever opens it.
  def url_is_web_address
    return if url.blank?

    uri = URI.parse(url.strip)
    errors.add(:url, :invalid) unless uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    errors.add(:url, :invalid)
  end

  def url_belongs_to_provider
    return if url.blank? || provider_config.nil?
    return if generator == "stay22" && Affiliate::Stay22.link?(url)

    errors.add(:url, :invalid_for_provider, provider: provider_name) unless provider_config.accepts_url?(url)
  end

  def reclassify_property
    ClassifyPropertyJob.perform_later(property_id)
  end
end
