module OtaLinks
  # How far the booking-site links are checked: per site, how many active
  # listings are matched, missing, uncertain and unreviewed, for every
  # property, the listed ones and those in guides. Done once no listing is
  # unreviewed (uncertain ones wait in the admin queue).
  class Status
    def counts(scope = Listing.active.otas)
      grouped = scope.group(:provider, :ota_status).count
      Listing::OTAS.index_with do |ota|
        Listing::OTA_STATUSES.index_with { |status| grouped.fetch([ ota, status ], 0) }
      end
    end

    def all
      @all ||= counts
    end

    def listed
      @listed ||= counts(Listing.active.otas.where(property_id: Property.published.select(:id)))
    end

    def guides
      @guides ||= counts(Listing.active.otas.where(property_id: OtaLinks.guide_property_ids))
    end

    def unreviewed
      all.sum { |_, statuses| statuses.fetch("unreviewed") }
    end

    def done?
      unreviewed.zero?
    end

    def report
      lines = []
      { "All listings" => all, "Listed on the site" => listed, "In guides" => guides }.each do |title, table|
        lines << "#{title}:"
        table.each do |ota, statuses|
          lines << format("  %-8s %s", ota, statuses.map { |status, count| "#{count} #{status}" }.join(", "))
        end
      end
      lines << (done? ? "Done: no listing is unreviewed." : "#{unreviewed} unreviewed listing(s) left.")
      lines.join("\n")
    end
  end
end
