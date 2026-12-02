module AdminHelper
  IMPORT_STEPS = {
    "coastline" => "Coastline", "inland_water" => "Lakes", "beaches" => "Beaches",
    "roads" => "Roads", "accommodations" => "Accommodation"
  }.freeze

  # "On the site · Kassandra" for the property list a property page steps through.
  def property_list_label(list)
    destination = Destination.find_by(id: list["destination_id"]) if list["destination_id"].present?
    search = "“#{list['q']}”" if list["q"].present?
    [ Admin::PropertiesController::VIEWS.fetch(list["view"], "All"), destination&.name, search ].compact.join(" · ")
  end

  def admin_visibility(property)
    if property.hidden? then "hidden"
    elsif property.osm_missing_since then "not in OSM"
    elsif property.excluded_kind? then "kind not shown"
    elsif property.duplicate_of_id then "repeats #{property.duplicate_of&.name}"
    elsif property.non_lodging? then "waiting for approval (#{property.non_lodging_tag})"
    elsif property.outside_destination_area? then "outside the destination's area"
    elsif property.listed? then "listed"
    else "nothing nearby"
    end
  end

  def import_status_badge(run)
    status = run.interrupted? ? "interrupted" : run.status
    tag.span(status.humanize, class: [ "import-status", "import-status--#{status}" ])
  end

  # One line on where an import stands or how it ended.
  def import_status_detail(run)
    if run.interrupted?
      "Stopped without finishing (probably a restart). Start it again."
    elsif run.queued?
      "Waiting to start…"
    elsif run.running?
      "#{import_step_label(run.step)} (step #{run.steps_done + 1} of #{run.steps_total || '?'})…"
    elsif run.retrying?
      run.error
    elsif run.succeeded?
      "Finished #{time_ago_in_words(run.finished_at)} ago in #{import_duration(run)} · #{import_counts(run)}"
    else
      "Failed #{time_ago_in_words(run.finished_at || run.updated_at)} ago: #{run.error.to_s.truncate(160)}"
    end
  end

  def import_step_label(step)
    return "Starting" if step.blank?
    return step.sub("measuring", "Measuring properties") if step.start_with?("measuring")

    IMPORT_STEPS.fetch(step, step.humanize)
  end

  def import_counts(run)
    counts = run.counts
    parts = [ pluralize(counts["accommodations"].to_i, "property"), pluralize(counts["coastline"].to_i, "coastline way"),
              pluralize(counts["beaches"].to_i, "beach"), pluralize(counts["roads"].to_i, "road") ]
    parts << "#{pluralize(counts['removed_features'], 'map feature')} removed (gone from OSM)" if counts["removed_features"].to_i.positive?
    parts << "#{pluralize(counts['missing_from_osm'], 'property')} no longer in OSM" if counts["missing_from_osm"].to_i.positive?
    parts << "#{counts['measurement_failures']} could not be measured" if counts["measurement_failures"].to_i.positive?
    parts.join(", ")
  end

  # Relative time, with the exact UTC time on hover.
  def import_time(time)
    tag.time("#{time_ago_in_words(time)} ago", datetime: time.iso8601, title: time.utc.strftime("%-d %b %Y %H:%M UTC"))
  end

  def import_duration(run)
    seconds = run.duration.to_i
    seconds < 90 ? "#{seconds} s" : "#{(seconds / 60.0).round} min"
  end

  # "12.5%", or "–" when there is nothing to divide by.
  def analytics_rate(rate)
    rate ? number_to_percentage(rate * 100, precision: 1) : "–"
  end

  # A bar for a count relative to the largest in its table (a <meter>, so
  # no inline style is needed).
  def analytics_bar(value, max)
    tag.meter(value, value:, min: 0, max: [ max, 1 ].max, class: "analytics-bar", "aria-hidden": "true")
  end

  # The booking site's own search for a property, for an admin looking it up
  # by hand (opened directly, never through /go or Stay22).
  def ota_search_url(listing)
    property = listing.property
    query = [ property.name, property.destination&.name ].compact.join(", ")
    case listing.provider
    when "booking" then "https://www.booking.com/searchresults.html?#{URI.encode_www_form(ss: query)}"
    when "expedia" then "https://www.expedia.com/Hotel-Search?#{URI.encode_www_form(destination: query)}"
    when "agoda" then "https://www.agoda.com/search?#{URI.encode_www_form(textToSearch: query)}"
    end
  end

  def ota_status_badge(listing)
    tag.span(listing.ota_status.humanize, class: [ "ota-status", "ota-status--#{listing.ota_status}" ])
  end
end
