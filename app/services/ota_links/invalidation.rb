module OtaLinks
  # A match (or "missing") holds for the name and position it was made for.
  # When the property is renamed or moves more than MAX_MOVE_M, a matched
  # automatic link becomes uncertain (its page kept as the candidate for an
  # admin to confirm again) and a missing one unreviewed. Listings an admin
  # entered are the admin's and are not touched.
  class Invalidation
    MAX_MOVE_M = 30
    EARTH_RADIUS_M = 6_371_000

    def initialize(property, previous_name: nil, previous_point: nil)
      @property = property
      @previous_name = previous_name
      @previous_point = previous_point
    end

    # Returns how many listings changed.
    def call
      @property.listings.where(ota_status: %w[matched missing]).where.not(generator: nil).to_a.count do |listing|
        next false unless stale?(listing)

        if listing.ota_matched?
          listing.update!(ota_status: "uncertain", candidate_hotel_id: listing.ota_hotel_id,
                          candidate_url: listing.canonical_url, ota_hotel_id: nil, canonical_url: nil,
                          confirmed_at: nil, match_source: "invalidated")
        else
          listing.update!(ota_status: "unreviewed", match_source: "invalidated", confirmed_at: nil)
        end
        true
      end
    end

    def self.distance_m(lat1, lng1, lat2, lng2)
      rad = Math::PI / 180
      dlat = (lat2 - lat1) * rad
      dlng = (lng2 - lng1) * rad
      a = (Math.sin(dlat / 2)**2) + (Math.cos(lat1 * rad) * Math.cos(lat2 * rad) * (Math.sin(dlng / 2)**2))
      2 * EARTH_RADIUS_M * Math.asin(Math.sqrt(a))
    end

    private

    def stale?(listing)
      name = listing.name_snapshot.presence || @previous_name || @property.name
      return true if name != @property.name

      lat, lng = if listing.lat_snapshot && listing.lng_snapshot
        [ listing.lat_snapshot, listing.lng_snapshot ]
      elsif @previous_point
        [ @previous_point.y, @previous_point.x ]
      end
      return false if lat.nil? || @property.lonlat.nil?

      self.class.distance_m(lat, lng, @property.lonlat.y, @property.lonlat.x) > MAX_MOVE_M
    end
  end
end
