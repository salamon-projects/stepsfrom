require "rails_helper"

RSpec.describe "Admin analytics" do
  let(:destination) { create(:destination, name: "Hvar") }
  let(:guide_path_string) { "/guides/hvar-beachfront-hotels" }
  let(:hotel) { create(:property, :direct, destination:, name: "Hotel Amfora") }
  let(:listing) { create(:listing, property: hotel) }

  def document
    Nokogiri::HTML(response.body)
  end

  def section(title)
    document.css("section.admin-card").find { |card| card.at_css("h2").text == title }
  end

  def rows(title)
    section(title).css("tbody tr").map { |row| row.css("td").map { |cell| cell.text.squish } }
  end

  def view(path, at: 1.hour.ago, visitor: "v1", **attributes)
    PageView.create!(occurred_at: at, path:, visitor_hash: visitor, device: "desktop", **attributes)
  end

  before do
    view "/", visitor: "v1", referrer_host: "www.google.com", utm_source: "newsletter", utm_campaign: "spring"
    view "/", visitor: "v2", country: "DE", device: "mobile"
    view guide_path_string, visitor: "v1"
    view guide_path_string, visitor: "v2"
    view guide_path_string, visitor: "v3", at: 3.days.ago
    view "/privacy", at: 20.days.ago
    view "/privacy", at: 200.days.ago

    OutboundClick.create!(listing:, property: hotel, provider: "booking", source_path: guide_path_string, created_at: 2.hours.ago)
    OutboundClick.create!(provider: "getyourguide", source_path: guide_path_string, created_at: 2.hours.ago)
    OutboundClick.create!(provider: "viator", source_path: "/destinations/hvar", created_at: 2.hours.ago)
    OutboundClick.create!(provider: "viator", source_path: "/destinations/hvar", created_at: 5.days.ago)
  end

  it "requires signing in" do
    get admin_analytics_path

    expect(response).to redirect_to(admin_login_path)
  end

  it "is linked from the admin menu" do
    sign_in_admin
    get admin_properties_path

    expect(document.at_css("nav.site-nav a[href='#{admin_analytics_path}']").text).to eq("Analytics")
  end

  it "shows the last 24 hours" do
    sign_in_admin
    get admin_analytics_path(days: 1)

    expect(response).to have_http_status(:ok)
    expect(document.at_css(".admin-tabs a[aria-current=page]").text).to eq("Last 24 hours")
    summary = document.css(".analytics-kpis .stat").to_h { |item| [ item.at_css(".stat__label").text, item.at_css(".stat__value").text ] }
    expect(summary).to eq("Page views" => "4", "Visitors" => "2", "Click-outs" => "3", "Click-out rate" => "75.0%")
    expect(document.css(".analytics-kpis .stat__change").map(&:text).map(&:squish)).to eq(
      [ "No data for the previous 24 hours" ] * 3 + [ "Nothing to compare with the previous 24 hours" ]
    )
    expect(rows("Top pages").map { |row| row.first(3) }).to eq([ [ "/", "2", "2" ], [ guide_path_string, "2", "2" ] ])
    expect(rows("Top referrers").map(&:first)).to eq([ "www.google.com" ])
    expect(rows("Campaigns (UTM)").map { |row| row.first(3) }).to eq([ %w[newsletter – spring] ])
    expect(rows("Countries").map(&:first)).to eq([ "DE" ])
    expect(rows("Click-outs by site").map { |row| row.first(3) }).to contain_exactly(
      [ "Booking.com", "1", "33%" ], [ "GetYourGuide", "1", "33%" ], [ "Viator", "1", "33%" ]
    )
    expect(rows("Where visits from other sites come from").map { |row| row.first(3) }).to eq([ [ "Search engines www.google.com", "1", "100%" ] ])
    expect(document.css("#traffic-chart .chart__col").size).to eq(25)
    expect(document.at_css("#traffic-chart h2").text).to eq("Page views by hour")
    expect(rows("Most clicked properties")).to eq([ [ "Hotel Amfora", "Booking.com", "1" ] ])
    expect(rows("Things to do (activity sites)")).to contain_exactly(
      [ "GetYourGuide", "Hvar", guide_path_string, "1" ], [ "Viator", "Hvar", "/destinations/hvar", "1" ]
    )
    expect(rows("Guide click-through")).to eq([ [ "Hvar beachfront hotels, measured to the water #{guide_path_string}", "2", "2", "100.0%" ] ])
    expect(response.body).not_to include("style=")
  end

  it "shows the last 7 days by default, day by day" do
    sign_in_admin
    get admin_analytics_path

    expect(document.at_css(".admin-tabs a[aria-current=page]").text).to eq("Last 7 days")
    days = document.css("#traffic-chart .chart__table tbody tr").map { |row| row.css("td").map(&:text) }
    expect(days.size).to eq(8)
    expect(days.sum { |row| row[1].to_i }).to eq(5)
    expect(days.sum { |row| row[3].to_i }).to eq(4)
    expect(document.css("#traffic-chart .chart__col").size).to eq(8)
    expect(document.css("#traffic-chart .chart__peak").map(&:text)).to eq([ "4" ])
    expect(rows("Things to do (activity sites)")).to include([ "Viator", "Hvar", "/destinations/hvar", "2" ])
    expect(rows("Guide click-through").first.drop(1)).to eq([ "3", "2", "66.7%" ])
  end

  it "shows the last 30 days and nothing older" do
    sign_in_admin
    get admin_analytics_path(days: 30)

    expect(response).to have_http_status(:ok)
    expect(document.at_css(".admin-tabs a[aria-current=page]").text).to eq("Last 30 days")
    expect(rows("Top pages").find { |row| row.first == "/privacy" }[1]).to eq("1")
    expect(document.css("#traffic-chart .chart__table tbody tr").size).to eq(31)
  end

  it "compares the figures with the period before" do
    view "/", at: 8.days.ago
    view "/", at: 9.days.ago, visitor: "v9"
    sign_in_admin
    get admin_analytics_path(days: 7)

    changes = document.css(".analytics-kpis .stat").to_h { |item| [ item.at_css(".stat__label").text, item.at_css(".stat__change").text.squish ] }
    expect(changes["Page views"]).to eq("▲ Up 150% vs previous 7 days")
    expect(changes["Click-outs"]).to eq("No data for the previous 7 days")
    expect(changes["Visitors"]).to eq("▲ Up 50% vs previous 7 days")
    expect(document.css(".analytics-glance li").map { |item| item.text.squish }).to eq([
      "Busiest day: #{I18n.l(Date.current, format: '%a %-d %b')}, with 4 page views.",
      "Most viewed page: #{guide_path_string} (60% of page views).",
      "Of the 1 page view that came from another site, 100% came from Search engines.",
      "Most click-outs went to Viator (50% of 4 click-outs)."
    ])
  end

  it "shows the last 90 days" do
    sign_in_admin
    get admin_analytics_path(days: 90)

    expect(document.at_css(".admin-tabs a[aria-current=page]").text).to eq("Last 90 days")
    expect(document.css("#traffic-chart .chart__col").size).to eq(91)
  end

  it "renders with no data" do
    PageView.delete_all
    OutboundClick.delete_all
    sign_in_admin
    get admin_analytics_path(days: 7)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("No page views in this period.", "No click-outs in this period.")
    expect(document.css(".chart__svg")).to be_empty
  end
end
