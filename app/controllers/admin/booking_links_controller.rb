module Admin
  # The booking-link queue: for each property, its listing on Booking.com,
  # Expedia and Agoda, with what the audit or the backfill found. An admin
  # opens the candidate page on the site itself (never through /go or Stay22,
  # so no click is counted), then confirms it, pastes the right page, marks
  # the stay missing from the site, or resets the listing for another look.
  # Guide properties first, in guide order, then the most clicked.
  class BookingLinksController < BaseController
    PER_PAGE = 50
    STATUSES = {
      "to_review" => "To review (uncertain or unreviewed)",
      "uncertain" => "Uncertain",
      "unreviewed" => "Unreviewed",
      "matched" => "Matched",
      "missing" => "Missing",
      "all" => "All"
    }.freeze

    before_action :set_listing, only: %i[confirm paste missing reset]

    def index
      @filters = filters
      @destinations = Destination.ordered
      @status = OtaLinks::Status.new
      guide_ids = OtaLinks.guide_property_ids
      @guide_ranks = guide_ids.each_with_index.to_h { |id, index| [ id, index + 1 ] }

      listings = filtered_listings
      properties = Property.where(id: listings.select(:property_id))
      properties = properties.published unless @filters[:stays] == "all"
      properties = properties.where(id: guide_ids) if @filters[:stays] == "guides"
      properties = properties.where(destination_id: @filters[:destination_id]) if @filters[:destination_id]

      order = OtaLinks.priority_order(guide_ids)
      # Strong candidates first among uncertain ones.
      if @filters[:status] == "uncertain"
        confidence = listings.where("listings.property_id = properties.id").select("MAX(listings.confidence)").to_sql
        order.insert(1, Arel.sql("(#{confidence}) DESC NULLS LAST"))
      end
      @pagy, @properties = pagy(properties.preload(:destination, :active_listings).order(*order), limit: PER_PAGE)
      redirect_past_last_page(@pagy)
    end

    # Accepts the candidate page (or, without one, that the automatic link
    # opens this property).
    def confirm
      @listing.confirm!(by: admin_name)
      back notice: "#{@listing.provider_name} page for #{@listing.property.name} confirmed."
    end

    def paste
      if @listing.paste!(params[:url], by: admin_name)
        back notice: "#{@listing.provider_name} page for #{@listing.property.name} saved."
      else
        back alert: "That is not a #{@listing.provider_name} property page: #{params[:url].to_s.truncate(120)}"
      end
    end

    def missing
      @listing.mark_missing!(by: admin_name)
      back notice: "#{@listing.property.name} marked missing from #{@listing.provider_name}; its button is gone."
    end

    def reset
      @listing.reset_link!
      back notice: "#{@listing.provider_name} link for #{@listing.property.name} reset to unreviewed."
    end

    private

    def filters
      {
        ota: params[:ota].presence_in(Listing::OTAS),
        status: params[:status].presence_in(STATUSES.keys) || "to_review",
        destination_id: params[:destination_id].presence&.to_i,
        min_confidence: params[:min_confidence].presence&.then { |value| BigDecimal(value, exception: false) }&.clamp(0, 1),
        stays: params[:stays].presence_in(%w[listed guides all]) || "listed"
      }
    end

    def filtered_listings
      listings = Listing.active.otas
      listings = listings.where(provider: @filters[:ota]) if @filters[:ota]
      case @filters[:status]
      when "to_review" then listings = listings.to_review
      when "all" then nil
      else listings = listings.where(ota_status: @filters[:status])
      end
      listings = listings.where(confidence: @filters[:min_confidence]..) if @filters[:min_confidence]
      listings
    end

    def set_listing
      @listing = Listing.otas.includes(:property).find(params[:id])
    end

    def back(**flash)
      redirect_back_or_to admin_booking_links_path, **flash
    end

    def admin_name
      admin_credentials.first.presence || Listing::ADMIN_SOURCE
    end
  end
end
