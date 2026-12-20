# Figures and charts for the admin analytics dashboard (admin/analytics).
# Charts are inline SVG drawn with attributes and CSS classes only (the CSP
# allows no inline style); analytics_charts.js adds a styled tooltip, and
# without it each column's <title> is the browser's own tooltip.
module AnalyticsHelper
  # viewBox widths close to the width the chart is shown at on a laptop, so
  # text keeps about the same size: a full-width card and a half-width one.
  CHART_WIDTHS = { full: 980, half: 470 }.freeze
  CHART_HEIGHT = 210
  CHART_MARGIN = { top: 22, right: 24, bottom: 28, left: 44 }.freeze
  MAX_BAR = 24
  CORNER = 4

  # "previous 7 days" / "previous 24 hours"
  def analytics_previous_label(report)
    report.days == 1 ? "previous 24 hours" : "previous #{report.days} days"
  end

  # The change against the previous period: a signed percentage for counts,
  # percentage points for a rate, with an arrow and a class for its direction.
  def analytics_change(current, previous, period:, rate: false)
    if rate
      return tag.p("Nothing to compare with the #{period}", class: "stat__change") if current.nil? || previous.nil?

      diff = ((current - previous) * 100).round(1)
      amount = "#{format('%.1f', diff.abs)} pts"
    else
      return tag.p("No data for the #{period}", class: "stat__change") if previous.zero?

      diff = ((current - previous) * 100.0 / previous).round
      amount = "#{number_with_delimiter(diff.abs)}%"
    end
    direction = if diff.positive? then "up" elsif diff.negative? then "down" else "flat" end
    arrow = { "up" => "▲", "down" => "▼", "flat" => "=" }.fetch(direction)
    text = direction == "flat" ? "No change" : "#{direction == 'up' ? 'Up' : 'Down'} #{amount}"
    tag.p(class: "stat__change stat__change--#{direction}") do
      safe_join([ tag.span(arrow, class: "stat__arrow", "aria-hidden": "true"), " #{text} vs #{period}" ])
    end
  end

  # 1,284 below ten thousand, then 12K / 1.2M.
  def analytics_compact(number)
    return number_with_delimiter(number) if number < 10_000

    number_to_human(number, precision: 2, significant: true, format: "%n%u", units: { thousand: "K", million: "M" })
  end

  def analytics_share(part, whole)
    whole.positive? ? number_to_percentage(part * 100.0 / whole, precision: 0) : "–"
  end

  def analytics_bucket_label(bucket, long: false)
    if bucket.hourly
      long ? "#{l(bucket.starts_at, format: '%a %-d %b')}, #{bucket.starts_at.strftime('%H:00')}–#{(bucket.starts_at + 1.hour).strftime('%H:00')} UTC" : bucket.starts_at.strftime("%H:00")
    else
      l(bucket.starts_at, format: long ? "%a %-d %b" : "%-d %b")
    end
  end

  # A column chart of one measure of the timeline (one series, so no
  # legend): hairline grid with round ticks, columns of at most 24px with
  # rounded tops, the peak labelled, every column a hover/focus target whose
  # tooltip gives all three measures. metric is :views or :clicks.
  def analytics_column_chart(buckets, metric:, title:, size: :full)
    chart_width = CHART_WIDTHS.fetch(size)
    values = buckets.map { |bucket| bucket.public_send(metric) }
    ticks = analytics_ticks(values.max.to_i)
    top = ticks.last.to_f
    m = CHART_MARGIN
    plot_width = chart_width - m[:left] - m[:right]
    plot_height = CHART_HEIGHT - m[:top] - m[:bottom]
    base = m[:top] + plot_height
    band = plot_width.fdiv([ buckets.size, 1 ].max)
    bar = [ MAX_BAR, band * 0.72 ].min
    label_every = (buckets.size / (size == :full ? 10.0 : 5.0)).ceil
    peak = values.index(values.max) if values.max.to_i.positive?

    grid = ticks.map do |tick|
      y = (base - tick / top * plot_height).round(1)
      safe_join([
        tag.line(x1: m[:left], x2: chart_width - m[:right], y1: y, y2: y, class: tick.zero? ? "chart__axis" : "chart__grid"),
        tag.text(analytics_compact(tick), x: m[:left] - 8, y: y + 4, class: "chart__tick", "text-anchor": "end")
      ])
    end

    columns = buckets.each_with_index.map do |bucket, index|
      x0 = m[:left] + index * band
      x = (x0 + (band - bar) / 2).round(2)
      value = values[index]
      height = (value / top * plot_height).round(2)
      so_far = index == buckets.size - 1 ? " (so far)" : ""
      heading = "#{analytics_bucket_label(bucket, long: true)}#{so_far}"
      lines = [
        pluralize(number_with_delimiter(bucket.views), "page view"),
        pluralize(number_with_delimiter(bucket.visitors), "visitor"),
        pluralize(number_with_delimiter(bucket.clicks), "click-out")
      ]
      lines = lines.values_at(2, 0, 1) if metric == :clicks
      parts = [
        tag.title("#{heading}: #{lines.join(', ')}"),
        tag.rect(x: x0.round(2), y: m[:top], width: band.round(2), height: plot_height, class: "chart__hit")
      ]
      parts << tag.path(d: analytics_column_path(x, base, bar, height), class: "chart__bar") if height.positive?
      if index == peak
        parts << tag.text(analytics_compact(value), x: (x + bar / 2).round(2), y: (base - height - 6).round(2),
                                                    class: "chart__peak", "text-anchor": "middle")
      end
      if ((buckets.size - 1 - index) % label_every).zero?
        parts << tag.text(analytics_bucket_label(bucket), x: (x0 + band / 2).round(2), y: CHART_HEIGHT - 8,
                                                          class: "chart__label", "text-anchor": "middle")
      end
      tag.g(safe_join(parts), class: "chart__col", tabindex: 0, role: "listitem",
                              "aria-label": "#{heading}: #{lines.join(', ')}",
                              data: { tip_title: heading, tip_lines: lines.join("|") })
    end

    tag.svg(class: "chart__svg", viewBox: "0 0 #{chart_width} #{CHART_HEIGHT}", role: "img", "aria-label": title,
            preserveAspectRatio: "xMidYMid meet") do
      safe_join([ tag.g(safe_join(grid), "aria-hidden": "true"), tag.g(safe_join(columns), role: "list") ])
    end
  end

  # Round ticks from 0 that cover max, about five steps: 0/5/10/15/20,
  # 0/10/20/30/40/50 for 41.
  def analytics_ticks(max)
    return [ 0, 1 ] if max <= 0

    raw = max / 5.0
    magnitude = 10**Math.log10(raw).floor
    step = [ 1, 2, 2.5, 5, 10 ].map { |factor| factor * magnitude }.find { |candidate| candidate >= raw }
    step = step.to_i if step >= 1
    step = 1 if step < 1
    (0..(max.to_f / step).ceil).map { |i| i * step }
  end

  private

  # A column with 4px rounded top corners and a square foot on the baseline.
  def analytics_column_path(x, base, width, height)
    r = [ CORNER, width / 2, height ].min.round(2)
    top = (base - height).round(2)
    right = (x + width).round(2)
    "M#{x},#{base}V#{(top + r).round(2)}Q#{x},#{top} #{(x + r).round(2)},#{top}" \
      "H#{(right - r).round(2)}Q#{right},#{top} #{right},#{(top + r).round(2)}V#{base}Z"
  end
end
