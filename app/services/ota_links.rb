# Each listed property's own page on the booking sites in Listing::OTAS: the
# audit import (OtaLinks::AuditImport), invalidation when a property is
# renamed or moves (OtaLinks::Invalidation), the backfill (OtaLinks::Backfill)
# and the admin "Booking links" queue.
module OtaLinks
  module_function

  # Properties ranked in a published guide, in guide order: they come first
  # in the admin queue and the backfill.
  def guide_property_ids
    Guide.published.flat_map { |guide| guide.properties.map(&:id) }.uniq
  end

  # SQL ordering properties: guide properties in guide order, then the most
  # clicked, then by name.
  def priority_order(guide_ids)
    guide_rank = if guide_ids.any?
      ActiveRecord::Base.sanitize_sql_array([ "array_position(ARRAY[?]::bigint[], properties.id)", guide_ids ])
    else
      "NULL::integer"
    end
    clicks = "(SELECT COUNT(*) FROM outbound_clicks c WHERE c.property_id = properties.id)"
    [ Arel.sql("#{guide_rank} ASC NULLS LAST"), Arel.sql("#{clicks} DESC"), Arel.sql("properties.name"), Arel.sql("properties.id") ]
  end
end
