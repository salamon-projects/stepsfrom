# Logs a click-out (count_click?) and redirects to the booking site (through the affiliate
# tracking URL when configured).
class OutboundController < ApplicationController
  # Logged as an OutboundClick instead.
  skip_after_action :record_page_view

  # Our pages offer these links only for a stay, so one without valid dates
  # is an old or collected link (bots follow thousands of them a day): it
  # goes back to the property page, uncounted. So does a listing whose button
  # is not shown (the site does not have the property).
  def show
    listing = Listing.active.includes(:property).find(params[:listing_id])
    response.set_header("X-Robots-Tag", "noindex, nofollow")
    return redirect_to property_path(listing.property) unless listing.shown? && current_stay

    record_click(listing)
    redirect_to Affiliate::LinkBuilder.new(listing, current_stay).url, allow_other_host: true
  end

  # Search the area around the property on a site (Stay22 by name and
  # position), offered when no booking site is known to have it.
  def nearby
    listing = Listing.active.where(generator: "stay22").includes(property: :destination).find(params[:listing_id])
    response.set_header("X-Robots-Tag", "noindex, nofollow")
    return redirect_to property_path(listing.property) unless current_stay

    record_click(listing)
    url = Affiliate::Stay22.outbound_url(listing.url, stay: current_stay,
                                                      campaign: listing.property.destination&.slug)
    redirect_to url, allow_other_host: true
  end

  # An activity site's search for a destination (config/activities.yml). Not
  # found unless the site's partner ids are set.
  def activities
    provider = Affiliate::Activities.find_configured(params[:provider]) or raise ActiveRecord::RecordNotFound
    destination = Destination.published.find_by!(slug: params[:destination_id])

    path = source_path
    OutboundClick.create!(provider: provider.key, source_path: path, marked: marked?) if count_click?(path)

    response.set_header("X-Robots-Tag", "noindex, nofollow")
    redirect_to provider.url(destination), allow_other_host: true
  end

  private

  def record_click(listing)
    path = source_path
    return unless count_click?(path)

    stay = current_stay
    OutboundClick.create!(
      listing:, property: listing.property, provider: listing.provider,
      check_in: stay&.check_in, check_out: stay&.check_out, adults: stay&.adults, children: stay&.children,
      source_path: path, marked: marked?
    )
  end

  # Only a click made on one of our pages (the browser sends it as the
  # referrer) by something that looks like a browser; a crawler or link
  # checker opening /go links directly still gets redirected, uncounted.
  def count_click?(path)
    path.present? && !PageView.automated?(request)
  end

  # The link was marked by outbound_links.js, so the page's scripts ran. Only
  # recorded, to see how well it tells people from programs; every click is
  # redirected the same way.
  def marked?
    params[:marked] == "1"
  end

  # Path of the page the visitor clicked on, without host or query string.
  def source_path
    referer = URI.parse(request.referer.to_s)
    referer.path.presence if referer.host.nil? || referer.host == request.host
  rescue URI::InvalidURIError
    nil
  end
end
