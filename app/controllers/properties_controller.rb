class PropertiesController < ApplicationController
  before_action :redirect_excluded_kind, :redirect_duplicate

  def show
    @property = Property.published.preload(:destination, :active_listings, :waterfront).find_by!(slug: params[:id])
    @stay = Stay.from_params(params)
    @prices_pending = Prices.refresh(@property.active_listings.to_a, current_stay) if current_stay
    @offers = Offer.for_properties([ @property ], current_stay).fetch(@property.id, [])
  end

  private

  # A kind kept off the site (config/listing.yml) moves permanently to its
  # destination page, so search engines drop the old URL.
  def redirect_excluded_kind
    property = Property.where(kind: Property.excluded_kinds).find_by(slug: params[:id]) or return
    destination = Destination.published.find_by(id: property.destination_id) or return

    redirect_to destination_path(destination), status: :moved_permanently
  end

  # The same place mapped twice in OSM: its page moves to the one listed.
  # When an admin hid that one in favour of another of the hotel's points
  # (Harma Boutique Hotel: a node and, 79 m off, the building), it moves to
  # the nearest listed property of the same name instead.
  def redirect_duplicate
    property = Property.where.not(duplicate_of_id: nil).find_by(slug: params[:id]) or return
    original = Property.published.find_by(id: property.duplicate_of_id) || same_name_nearby(property) or return

    redirect_to property_path(original), status: :moved_permanently
  end

  SAME_NAME_REDIRECT_M = 200

  def same_name_nearby(property)
    Property.published.where(destination_id: property.destination_id).where.not(id: property.id)
            .where("lower(properties.name) = lower(?)", property.name)
            .where("ST_DWithin(properties.lonlat, ?::geography, ?)", property.lonlat.as_text, SAME_NAME_REDIRECT_M)
            .order(Arel.sql(ActiveRecord::Base.sanitize_sql_array([ "ST_Distance(properties.lonlat, ?::geography)", property.lonlat.as_text ])))
            .first
  end
end
