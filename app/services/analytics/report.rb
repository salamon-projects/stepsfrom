module Analytics
  # Figures for the admin analytics page (/admin/analytics) over the last 1,
  # 7, 30 or 90 days: page views (PageView) and click-outs (OutboundClick),
  # each headline figure compared with the period of the same length before.
  #
  # Visitors are counted by PageView#visitor_hash, which changes every UTC
  # day, so one person visiting on three days counts three times: the figure
  # is "visitors, unique per day", summed over the range.
  class Report
    RANGES = [ 1, 7, 30, 90 ].freeze
    DEFAULT_DAYS = 7
    TOP = 20
    VIEWS = Arel.sql("COUNT(*)")
    VISITORS = Arel.sql("COUNT(DISTINCT visitor_hash)")

    Row = Data.define(:label, :views, :visitors)
    Day = Data.define(:date, :views, :visitors, :clicks)
    # One column of the timeline chart: an hour (last 24 hours) or a UTC day.
    Bucket = Data.define(:starts_at, :hourly, :views, :visitors, :clicks)
    # Visits from other sites grouped by kind (config/analytics.yml).
    SourceKind = Data.define(:kind, :label, :views, :visitors, :hosts)
    PropertyClicks = Data.define(:property, :provider, :clicks)
    # Click-outs of a UTC day with and without the mark of outbound_links.js.
    MarkedClicks = Data.define(:date, :marked, :unmarked)
    ActivityClicks = Data.define(:provider, :destination, :source_path, :clicks)
    GuideRate = Data.define(:path, :guide, :views, :clicks) do
      def rate
        clicks.fdiv(views) if views.positive?
      end
    end

    attr_reader :days, :from, :to

    def initialize(days: nil, now: Time.current)
      @days = RANGES.include?(days.to_i) ? days.to_i : DEFAULT_DAYS
      @to = now
      @from = now - @days.days
    end

    # The period of the same length just before this one.
    def previous
      @previous ||= self.class.new(days:, now: from)
    end

    def page_views
      PageView.where(occurred_at: from..to)
    end

    def clicks
      OutboundClick.where(created_at: from..to)
    end

    def total_views
      @total_views ||= page_views.count
    end

    # Sum of each day's unique visitors (see the class comment).
    def visitors
      @visitors ||= page_views.distinct.count(:visitor_hash)
    end

    def total_clicks
      @total_clicks ||= clicks.count
    end

    # Click-outs per page view.
    def click_rate
      total_clicks.fdiv(total_views) if total_views.positive?
    end

    # One row per UTC day in the range, newest first.
    def daily
      views = page_views.group(Arel.sql("DATE(occurred_at)")).pluck(Arel.sql("DATE(occurred_at)"), VIEWS, VISITORS)
                        .to_h { |date, count, unique| [ date, [ count, unique ] ] }
      clicks_by_day = clicks.group(Arel.sql("DATE(created_at)")).count
      (from.utc.to_date..to.utc.to_date).reverse_each.map do |date|
        count, unique = views.fetch(date, [ 0, 0 ])
        Day.new(date:, views: count, visitors: unique, clicks: clicks_by_day.fetch(date, 0))
      end
    end

    # Oldest first: hours for the last 24 hours, else UTC days.
    def timeline
      days == 1 ? hourly_timeline : daily.reverse.map { |day| Bucket.new(starts_at: day.date, hourly: false, views: day.views, visitors: day.visitors, clicks: day.clicks) }
    end

    def top_pages
      tally(page_views, :path)
    end

    def top_referrers
      tally(page_views.where.not(referrer_host: nil), :referrer_host)
    end

    # Rows labelled [source, medium, campaign].
    def utm_campaigns
      scope = page_views.where.not(utm_source: nil).or(page_views.where.not(utm_medium: nil))
                        .or(page_views.where.not(utm_campaign: nil))
      tally(scope, :utm_source, :utm_medium, :utm_campaign)
    end

    # Visits with a referrer from another site, by kind of site (search
    # engines, AI assistants, social media, other sites), most visits first.
    def source_kinds
      by_host = page_views.where.not(referrer_host: nil).group(:referrer_host).pluck(:referrer_host, VIEWS, VISITORS)
      by_host.group_by { |host, _, _| self.class.source_kind(host) }.map do |kind, rows|
        SourceKind.new(kind:, label: SOURCE_KINDS.dig(kind, "label") || "Other sites",
                       views: rows.sum { |row| row[1] }, visitors: rows.sum { |row| row[2] },
                       hosts: rows.sort_by { |host, views, _| [ -views, host ] }.map(&:first))
      end.sort_by { |row| [ -row.views, row.label ] }
    end

    # Page views that came from another site (those with a referrer host).
    def referred_views
      @referred_views ||= page_views.where.not(referrer_host: nil).count
    end

    SOURCE_KINDS = Rails.application.config_for(:analytics).fetch(:referrer_kinds, {}).deep_stringify_keys.freeze

    # The kind of a referring host: the first kind in config/analytics.yml
    # with a domain the host is, or is a subdomain of; otherwise "other".
    def self.source_kind(host)
      host = host.to_s.downcase
      SOURCE_KINDS.each do |kind, config|
        domains = Array(config["domains"])
        return kind if domains.any? { |domain| host == domain || host.end_with?(".#{domain}") || google_like?(host, domain) }
      end
      "other"
    end

    # "google" in the list matches every Google domain (google.de, google.com.hr).
    def self.google_like?(host, domain)
      !domain.include?(".") && host.split(".").include?(domain)
    end

    def countries
      tally(page_views.where.not(country: nil), :country)
    end

    def devices
      tally(page_views.where.not(device: nil), :device)
    end

    # Click-outs by site, booking and activity sites together: [key, count].
    def clicks_by_provider
      clicks.group(:provider).order(VIEWS.desc, :provider).count.to_a
    end

    # Marked and unmarked click-outs per UTC day, newest first; only days with
    # clicks, and not those from before the mark was recorded.
    def marked_clicks
      date = Arel.sql("DATE(created_at)")
      counts = clicks.where.not(marked: nil).group(date, :marked).count
      counts.keys.map(&:first).uniq.sort.reverse.map do |day|
        MarkedClicks.new(date: day, marked: counts.fetch([ day, true ], 0), unmarked: counts.fetch([ day, false ], 0))
      end
    end

    # The properties (and booking sites) clicked out to most.
    def top_properties
      counts = clicks.where.not(property_id: nil).group(:property_id, :provider)
                     .order(VIEWS.desc, :property_id).limit(TOP).count
      properties = Property.where(id: counts.keys.map(&:first)).index_by(&:id)
      counts.filter_map do |(property_id, provider), count|
        property = properties[property_id] or next
        PropertyClicks.new(property:, provider:, clicks: count)
      end
    end

    # Clicks on "Things to do" (/go/activities/...), which record no listing:
    # by site and the page clicked on, with that page's destination.
    def activity_clicks
      counts = activity_scope.group(:provider, :source_path).order(VIEWS.desc, :provider, :source_path).count
      counts.map do |(provider, path), count|
        ActivityClicks.new(provider:, destination: destination_for(path), source_path: path, clicks: count)
      end
    end

    def activity_clicks_by_provider
      activity_scope.group(:provider).order(VIEWS.desc, :provider).count.to_a
    end

    # Page views of each guide page and the click-outs made from it, for
    # published guides and any guide path seen in the range.
    def guide_rates
      views = page_views.where("path LIKE ?", "/guides/%").group(:path).count
      clicks_by_path = clicks.where("source_path LIKE ?", "/guides/%").group(:source_path).count
      guides = Guide.all.index_by { |guide| "/guides/#{guide.slug}" }
      published = Guide.published.map { |guide| "/guides/#{guide.slug}" }
      (published + views.keys + clicks_by_path.keys).uniq.map do |path|
        GuideRate.new(path:, guide: guides[path], views: views.fetch(path, 0), clicks: clicks_by_path.fetch(path, 0))
      end.sort_by { |row| [ -row.views, -row.clicks, row.path ] }
    end

    def provider_name(key)
      Affiliate::Provider.find(key)&.name ||
        Affiliate::Activities.providers.find { |provider| provider.key == key }&.name || key
    end

    private

    def hourly_timeline
      hour = Arel.sql("DATE_TRUNC('hour', occurred_at)")
      views = page_views.group(hour).pluck(hour, VIEWS, VISITORS).to_h { |time, count, unique| [ time.to_i, [ count, unique ] ] }
      click_hour = Arel.sql("DATE_TRUNC('hour', created_at)")
      clicks_by_hour = clicks.group(click_hour).count.transform_keys(&:to_i)
      first = from.utc.beginning_of_hour
      (0..((to.utc.beginning_of_hour - first) / 1.hour).round).map do |offset|
        starts_at = first + offset.hours
        count, unique = views.fetch(starts_at.to_i, [ 0, 0 ])
        Bucket.new(starts_at:, hourly: true, views: count, visitors: unique, clicks: clicks_by_hour.fetch(starts_at.to_i, 0))
      end
    end

    def tally(scope, *columns)
      scope.group(*columns).order(VIEWS.desc, *columns).limit(TOP).pluck(*columns, VIEWS, VISITORS).map do |*labels, views, visitors|
        Row.new(label: columns.one? ? labels.first : labels, views:, visitors:)
      end
    end

    def activity_scope
      clicks.where(listing_id: nil, provider: Affiliate::Activities.providers.map(&:key))
    end

    # The destination of a destination or guide page path.
    def destination_for(path)
      kind, slug = path.to_s.match(%r{\A/(destinations|guides)/([^/]+)\z})&.captures
      slug = Guide.all.find { |guide| guide.slug == slug }&.destination_slug if kind == "guides"
      destinations[slug] if slug
    end

    def destinations
      @destinations ||= Destination.all.index_by(&:slug)
    end
  end
end
