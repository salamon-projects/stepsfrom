module OtaLinks
  # Walks every active listing on a booking site that is unreviewed or due a
  # new check (next_check_at), guide properties first, then the most clicked,
  # and asks the site's Resolver. Listings an admin set are skipped. A lookup
  # that fails leaves the listing unreviewed with last_error and a later
  # next_check_at; after MAX_CONSECUTIVE_FAILURES in a row the run stops.
  class Backfill
    MAX_CONSECUTIVE_FAILURES = 9
    RETRY_AFTER = 1.hour

    def initialize(ota, resolver: Resolver.for(ota), pause: 0)
      @ota = ota.to_s
      @resolver = resolver
      @pause = pause
    end

    # Returns counts by outcome (matched, uncertain, missing, failed), with
    # aborted: 1 when the run stopped after too many failures, or nil without
    # a resolver for the site.
    def call
      return unless @resolver

      counts = Hash.new(0)
      failures = 0
      due.each do |listing|
        outcome = resolve(listing)
        counts[outcome] += 1
        failures = outcome == "failed" ? failures + 1 : 0
        if failures >= MAX_CONSECUTIVE_FAILURES
          counts["aborted"] = 1
          break
        end
        sleep(@pause) if @pause.positive?
      end
      counts
    end

    def due
      guide_ids = OtaLinks.guide_property_ids
      Listing.active.not_set_by_admin.where(provider: @ota).where.not(generator: nil)
             .where("listings.ota_status = 'unreviewed' OR listings.next_check_at <= ?", Time.current)
             .joins(:property).includes(:property)
             .order(*OtaLinks.priority_order(guide_ids))
             .to_a
    end

    private

    def resolve(listing)
      result = @resolver.resolve(listing)
      listing.update!(attributes_for(result).merge(listing.snapshot))
      result.status
    rescue Resolver::LookupFailed, Timeout::Error, SocketError, SystemCallError => e
      listing.update!(ota_status: "unreviewed", last_error: "#{e.class}: #{e.message}".truncate(500),
                      check_attempts: listing.check_attempts + 1,
                      next_check_at: Time.current + (RETRY_AFTER * (2**[ listing.check_attempts, 6 ].min)))
      "failed"
    end

    def attributes_for(result)
      common = { match_source: @resolver.source, confidence: result.confidence, evidence: result.evidence,
                 matched_name: result.name, checked_at: Time.current, last_error: nil, check_attempts: 0,
                 next_check_at: nil, distance_m: nil, ota_hotel_id: nil, canonical_url: nil,
                 candidate_hotel_id: nil, candidate_url: nil, confirmed_at: nil }
      link = OtaLinks::UrlParser.parse(@ota, result.url) || OtaLinks::UrlParser.parse(@ota, result.hotel_id.to_s)
      case result.status
      when "matched"
        if link
          common.merge(ota_status: "matched", ota_hotel_id: link.hotel_id, canonical_url: link.url, confirmed_at: Time.current)
        else
          common.merge(ota_status: "uncertain")
        end
      when "missing"
        common.merge(ota_status: "missing")
      else
        common.merge(ota_status: "uncertain", candidate_hotel_id: link&.hotel_id, candidate_url: link&.url)
      end
    end
  end
end
