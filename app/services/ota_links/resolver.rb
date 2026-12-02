module OtaLinks
  # Finds a listing's property on one booking site. Subclasses implement
  # #resolve(listing) and return a Result; a lookup that could not be made
  # (blocked, rate-limited, timed out) raises LookupFailed, which leaves the
  # listing unreviewed: a failure is never "missing".
  #
  # TODO: no live resolvers yet (Agoda suggest + property coordinates,
  # Booking's hotel sitemaps, Expedia). See the backfill notes in README.
  class Resolver
    class LookupFailed < StandardError; end

    Result = Data.define(:status, :hotel_id, :url, :name, :lat, :lng, :confidence, :evidence) do
      def initialize(status:, hotel_id: nil, url: nil, name: nil, lat: nil, lng: nil, confidence: nil, evidence: nil)
        raise ArgumentError, "unknown status #{status}" unless %w[matched uncertain missing].include?(status.to_s)

        super(status: status.to_s, hotel_id:, url:, name:, lat:, lng:, confidence:, evidence:)
      end
    end

    # Resolvers by site; empty until one is built and cleared with the site.
    def self.for(ota)
      registry[ota.to_s]
    end

    def self.registry
      @registry ||= {}
    end

    def source
      "resolver_#{self.class.name.demodulize.underscore}"
    end

    def resolve(_listing)
      raise NotImplementedError
    end
  end
end
