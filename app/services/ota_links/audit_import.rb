require "csv"

module OtaLinks
  # Loads the offline audit of every listed property on Booking.com, Expedia
  # and Agoda (db/data/ota_link_audit.csv) into the listings. Safe to run
  # again: the same file gives the same rows, and a listing an admin set
  # (match_source "admin") or entered is never overwritten. Every other
  # automatic listing follows the file, so an updated audit upgrades earlier
  # imports (uncertain to matched, a refreshed page or confidence, uncertain
  # to missing).
  #
  # A row finds its listing by go_id (the id behind /go/:id), checked against
  # the row's slug and site, else by slug and site. Its status becomes:
  # - matched with confidence >= MATCH_MIN: matched (the page, confirmed at
  #   checked_at);
  # - missing with confidence >= MISSING_MIN: missing (the button goes);
  # - blocked or pending: unreviewed, with the evidence as last_error;
  # - anything else: uncertain, with the row's page or first candidate for an
  #   admin to confirm.
  # A match made for another name, or a point more than
  # Invalidation::MAX_MOVE_M away, becomes uncertain too.
  #
  # A listing already matched that the file now calls uncertain stays matched
  # when the row's page is the one it is matched to (the audit only grew less
  # sure); with another page, or none, the row applies.
  class AuditImport
    DEFAULT_PATH = Rails.root.join("db/data/ota_link_audit.csv")
    MATCH_MIN = BigDecimal("0.80")
    MISSING_MIN = BigDecimal("0.55")
    SOURCE = "audit_import".freeze

    attr_reader :counts

    def initialize(path = DEFAULT_PATH)
      @path = path
    end

    # Returns the counts: per site, the status each row maps to
    # ("booking.matched"), and how rows were applied (applied, unchanged,
    # admin_kept, matches_kept, not_found, invalid).
    def call
      @counts = Hash.new(0)
      rows = CSV.read(@path, headers: true)
      preload(rows)
      Listing.transaction do
        rows.each { |row| import(row) }
      end
      @counts
    end

    def summary
      lines = Listing::OTAS.map do |ota|
        statuses = Listing::OTA_STATUSES.map { |status| "#{@counts["#{ota}.#{status}"]} #{status}" }
        "#{ota}: #{statuses.join(', ')}"
      end
      lines << "low-confidence matches sent to uncertain: #{@counts['low_confidence_matches']}"
      lines << "matches made for another name or position, sent to uncertain: #{@counts['stale_matches']}"
      lines << "missing (button hidden): #{Listing::OTAS.map { |ota| "#{ota} #{@counts["#{ota}.missing"]}" }.join(', ')}"
      lines << %w[applied unchanged admin_kept matches_kept not_found invalid].map { |key| "#{@counts[key]} #{key.tr('_', ' ')}" }.join(", ")
      lines.join("\n")
    end

    private

    def import(row)
      ota = row["ota"].to_s
      return @counts["invalid"] += 1 unless Listing::OTAS.include?(ota)

      attributes = attributes_for(row, ota)
      @counts["#{ota}.#{attributes[:ota_status]}"] += 1

      listing = find_listing(row, ota)
      return @counts["not_found"] += 1 unless listing
      return @counts["admin_kept"] += 1 if listing.set_by_admin? || !listing.automatic?

      return @counts["matches_kept"] += 1 if same_match?(listing, row, attributes)

      attributes = stale_match_to_uncertain(listing.property, row, attributes)
      listing.assign_attributes(attributes)
      if listing.changed?
        listing.save!
        @counts["applied"] += 1
      else
        @counts["unchanged"] += 1
      end
    end

    def preload(rows)
      ids = rows.filter_map { |row| row["go_id"].to_s[/\A\d+\z/]&.to_i }
      @by_id = Listing.includes(:property).where(id: ids).index_by(&:id)
      by_slug = Property.where(slug: rows.map { |row| row["slug"] }.uniq).includes(:listings)
      @by_slug = by_slug.to_h { |property| [ property.slug, property.listings.index_by(&:provider) ] }
    end

    def find_listing(row, ota)
      listing = @by_id[row["go_id"].to_i]
      return listing if listing && listing.provider == ota && listing.property.slug == row["slug"]

      @by_slug.dig(row["slug"], ota)
    end

    def attributes_for(row, ota)
      confidence = decimal(row["confidence"])
      link = OtaLinks::UrlParser.parse(ota, row["direct_url"]) || OtaLinks::UrlParser.parse(ota, row["provider_id"])
      base = { confidence:, match_source: SOURCE, evidence: row["evidence"].presence, matched_name: row["ota_name"].presence,
               distance_m: integer(row["distance_m"]), checked_at: time(row["checked_at"]), check_attempts: 0,
               next_check_at: nil, last_error: nil, name_snapshot: row["name"].presence,
               lat_snapshot: float(row["lat"]), lng_snapshot: float(row["lng"]),
               ota_hotel_id: nil, canonical_url: nil, candidate_hotel_id: nil, candidate_url: nil, confirmed_at: nil }

      case row["status"]
      when "matched"
        if link && confidence && confidence >= MATCH_MIN
          base.merge(ota_status: "matched", ota_hotel_id: link.hotel_id, canonical_url: link.url, confirmed_at: base[:checked_at])
        else
          @counts["low_confidence_matches"] += 1
          uncertain(base, link, row, ota)
        end
      when "missing"
        if confidence && confidence >= MISSING_MIN
          base.merge(ota_status: "missing", matched_name: nil, distance_m: nil)
        else
          uncertain(base, link, row, ota)
        end
      when "blocked", "pending"
        base.merge(ota_status: "unreviewed", last_error: row["evidence"].presence || row["status"])
      else
        uncertain(base, link, row, ota)
      end
    end

    def uncertain(base, link, row, ota)
      candidate = link
      distance = base[:distance_m]
      name = base[:matched_name]
      if candidate.nil? && (first = candidates(row).first)
        candidate = candidate_link(ota, first)
        if candidate && first.is_a?(Hash)
          distance = integer(first["dist"])
          name = first["name"].presence
        end
      end
      base.merge(ota_status: "uncertain", candidate_hotel_id: candidate&.hotel_id, candidate_url: candidate&.url,
                 distance_m: distance, matched_name: name)
    end

    def candidates(row)
      parsed = JSON.parse(row["candidates"].presence || "[]")
      parsed.is_a?(Array) ? parsed : []
    rescue JSON::ParserError
      []
    end

    def candidate_link(ota, candidate)
      return OtaLinks::UrlParser.parse(ota, candidate) if candidate.is_a?(String)
      return unless candidate.is_a?(Hash)

      OtaLinks::UrlParser.parse(ota, candidate["url"]) || OtaLinks::UrlParser.parse(ota, candidate["id"].to_s)
    end

    # A matched listing the row calls uncertain while pointing at the same page,
    # for the property as it is now.
    def same_match?(listing, row, attributes)
      listing.ota_matched? && attributes[:ota_status] == "uncertain" && listing.canonical_url.present? &&
        attributes[:candidate_url] == listing.canonical_url && !stale?(listing.property, row, attributes)
    end

    # The audit matched the name and point it saw; a property renamed or moved
    # since needs a new look.
    def stale_match_to_uncertain(property, row, attributes)
      return attributes unless attributes[:ota_status] == "matched" && stale?(property, row, attributes)

      @counts["stale_matches"] += 1
      attributes.merge(ota_status: "uncertain", candidate_hotel_id: attributes[:ota_hotel_id],
                       candidate_url: attributes[:canonical_url], ota_hotel_id: nil, canonical_url: nil, confirmed_at: nil)
    end

    def stale?(property, row, attributes)
      lat, lng = attributes.values_at(:lat_snapshot, :lng_snapshot)
      moved = lat && lng && property.lonlat &&
              Invalidation.distance_m(lat, lng, property.lonlat.y, property.lonlat.x) > Invalidation::MAX_MOVE_M
      moved || (row["name"].present? && row["name"] != property.name)
    end

    def decimal(value)
      BigDecimal(value.to_s.strip).round(2) if value.to_s.strip.present?
    rescue ArgumentError
      nil
    end

    def integer(value)
      Float(value.to_s).round if value.to_s.strip.present?
    rescue ArgumentError
      nil
    end

    def float(value)
      Float(value.to_s) if value.to_s.strip.present?
    rescue ArgumentError
      nil
    end

    def time(value)
      Time.zone.parse(value.to_s) if value.present?
    rescue ArgumentError
      nil
    end
  end
end
