# The public URLs to submit to IndexNow: every page in the sitemap the first
# time, then those whose content changed since the last submission (a listed
# stay that changed, and the destination, country, guide and home pages that
# show it).
class IndexnowUrls
  include Rails.application.routes.url_helpers

  def default_url_options
    { host: Indexnow.host, protocol: "https" }
  end

  def initialize(since: nil)
    @since = since
  end

  def urls
    destinations = Destination.published.ordered.to_a
    properties = Property.published.where(destination: destinations).joins(:waterfront)
    properties = properties.where.not(verifications: { category: "walkable" }) if exclude_walkable?
    if @since
      properties = properties.where("GREATEST(properties.updated_at, verifications.updated_at) >= ?", @since)
      changed = properties.distinct.pluck(:destination_id) | destinations.select { |destination| destination.updated_at >= @since }.map(&:id)
      destinations = destinations.select { |destination| changed.include?(destination.id) }
    end
    return [] if destinations.empty? && properties.none?

    hubs = [ root_url ] +
           destinations.map(&:country_code).uniq.map { |code| country_url(Country.new(code)) } +
           destinations.map { |destination| destination_url(destination) } +
           Guide.for_destinations(destinations).map { |guide| guide_url(guide) }
    hubs + properties.pluck(:slug).map { |slug| property_url(slug) }
  end

  private

  # As in the sitemap (SitemapsController).
  def exclude_walkable?
    ActiveModel::Type::Boolean.new.cast(ENV["SITEMAP_EXCLUDE_WALKABLE"].presence) || false
  end
end
