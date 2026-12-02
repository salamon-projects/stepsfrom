module OtaLinks
  # Turns a URL (or id) pasted for a booking site into the property's id there
  # and its clean page URL, without affiliate, session or date parameters.
  # Searches, city and region pages are not a property's page and give nil.
  module UrlParser
    Link = Data.define(:hotel_id, :url)

    BOOKING_HOST = /(\A|\.)booking\.com\z/
    BOOKING_PATH = %r{\A/hotel/([a-z]{2})/([a-z0-9_\-]+?)(?:\.[a-z\-]+)?\.html\z}
    BOOKING_ID = %r{\A([a-z]{2})/([a-z0-9_\-]+)\z}
    EXPEDIA_HOST = /(\A|\.)expedia\.[a-z]{2,3}(\.[a-z]{2})?\z/
    EXPEDIA_PATH = %r{[./]h(\d+)\.Hotel-}
    AGODA_HOST = /(\A|\.)agoda\.com\z/
    AGODA_PARAMS = %w[selectedproperty hotel_id hotel].freeze
    NUMBER = /\A\d+\z/

    module_function

    def parse(ota, input)
      text = input.to_s.strip
      return if text.empty?

      case ota.to_s
      when "booking" then booking(text)
      when "expedia" then expedia(text)
      when "agoda" then agoda(text)
      end
    end

    # The clean page for an id already parsed.
    def url_for(ota, hotel_id)
      case ota.to_s
      when "booking" then "https://www.booking.com/hotel/#{hotel_id}.html"
      when "expedia" then "https://www.expedia.com/h#{hotel_id}.Hotel-Information"
      when "agoda" then "https://www.agoda.com/search?selectedproperty=#{hotel_id}&hotel=#{hotel_id}"
      end
    end

    def booking(text)
      if (match = BOOKING_ID.match(text.downcase))
        return link("booking", "#{match[1]}/#{match[2]}")
      end

      uri = web_uri(text, BOOKING_HOST) or return
      match = BOOKING_PATH.match(uri.path.downcase) or return
      link("booking", "#{match[1]}/#{match[2]}")
    end

    def expedia(text)
      return link("expedia", text) if NUMBER.match?(text)

      uri = web_uri(text, EXPEDIA_HOST) or return
      match = EXPEDIA_PATH.match(uri.path) or return
      link("expedia", match[1])
    end

    def agoda(text)
      return link("agoda", text) if NUMBER.match?(text)

      uri = web_uri(text, AGODA_HOST) or return
      params = URI.decode_www_form(uri.query.to_s).to_h { |key, value| [ key.downcase, value ] }
      id = AGODA_PARAMS.filter_map { |key| params[key] }.find { |value| NUMBER.match?(value) } or return
      link("agoda", id)
    end

    def web_uri(text, host_pattern)
      text = "https://#{text}" unless text.match?(%r{\A[a-z][a-z0-9+.\-]*://}i)
      uri = URI.parse(text)
      uri if uri.is_a?(URI::HTTP) && uri.host.present? && host_pattern.match?(uri.host.downcase)
    rescue URI::InvalidURIError
      nil
    end

    def link(ota, hotel_id)
      Link.new(hotel_id:, url: url_for(ota, hotel_id))
    end
    private_class_method :booking, :expedia, :agoda, :web_uri, :link
  end
end
