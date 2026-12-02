# A listing as shown to visitors, with its price for the searched stay when a
# fresh one is known. The cheapest priced offer is marked best.
#
# Only listings with a button are offered (Listing#shown?): a site known not
# to have the property is left out. When that leaves nothing but the property
# has an automatic Stay22 link, one "nearby" offer searches the area around it
# on a site instead (Offer#nearby).
Offer = Data.define(:listing, :quote, :best, :nearby) do
  def initialize(listing:, quote: nil, best: false, nearby: false)
    super
  end

  # Returns { property_id => [Offer, ...] }, cheapest first, then in the
  # configured provider order.
  def self.for_properties(properties, stay)
    all_listings = properties.flat_map(&:active_listings)
    listings = all_listings.select(&:shown?)
    quotes = quotes_for(listings, stay)

    offers = listings.group_by(&:property_id).transform_values do |property_listings|
      sorted = property_listings.sort_by do |listing|
        quote = quotes[listing.id]
        [ quote ? 0 : 1, quote&.total_cents.to_i, provider_rank(listing) ]
      end
      best_id = sorted.first.id if quotes[sorted.first.id]
      sorted.map { |listing| new(listing:, quote: quotes[listing.id], best: listing.id == best_id) }
    end

    all_listings.group_by(&:property_id).each do |property_id, property_listings|
      next if offers.key?(property_id)

      fallback = property_listings.select { |listing| listing.generator == "stay22" }.min_by { |listing| provider_rank(listing) }
      offers[property_id] = [ new(listing: fallback, nearby: true) ] if fallback
    end
    offers
  end

  def self.quotes_for(listings, stay)
    return {} unless stay&.valid? && listings.any?

    PriceQuote.fresh.for_stay(stay).where(listing_id: listings.map(&:id), currency: "EUR").index_by(&:listing_id)
  end

  def self.provider_rank(listing)
    order = Affiliate::Provider.keys
    order.index(listing.provider) || order.size
  end
end
