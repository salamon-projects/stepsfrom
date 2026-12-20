require "rails_helper"

RSpec.describe AnalyticsHelper do
  describe "#analytics_ticks" do
    it "covers the largest value with round steps from zero" do
      expect(helper.analytics_ticks(0)).to eq([ 0, 1 ])
      expect(helper.analytics_ticks(3)).to eq([ 0, 1, 2, 3 ])
      expect(helper.analytics_ticks(17)).to eq([ 0, 5, 10, 15, 20 ])
      expect(helper.analytics_ticks(930)).to eq([ 0, 200, 400, 600, 800, 1000 ])
      expect(helper.analytics_ticks(41)).to eq([ 0, 10, 20, 30, 40, 50 ])
    end
  end

  describe "#analytics_change" do
    it "gives the direction and size of a change" do
      expect(helper.analytics_change(150, 100, period: "previous 7 days")).to include("stat__change--up", "Up 50% vs previous 7 days")
      expect(helper.analytics_change(80, 100, period: "previous 7 days")).to include("stat__change--down", "Down 20%")
      expect(helper.analytics_change(5, 5, period: "previous 7 days")).to include("No change")
      expect(helper.analytics_change(5, 0, period: "previous 7 days")).to include("No data for the previous 7 days")
      expect(helper.analytics_change(0.034, 0.02, period: "previous 7 days", rate: true)).to include("Up 1.4 pts")
    end
  end

  it "draws nothing for an empty column and labels only the peak" do
    buckets = [ 0, 4, 2 ].each_with_index.map do |views, day|
      Analytics::Report::Bucket.new(starts_at: Date.new(2026, 12, 18 + day), hourly: false, views:, visitors: views, clicks: 0)
    end
    svg = Nokogiri::HTML.fragment(helper.analytics_column_chart(buckets, metric: :views, title: "Page views"))

    expect(svg.css(".chart__col").size).to eq(3)
    expect(svg.css(".chart__bar").size).to eq(2)
    expect(svg.css(".chart__peak").map(&:text)).to eq([ "4" ])
    expect(svg.css(".chart__col").last["aria-label"]).to eq("Sun 20 Dec (so far): 2 page views, 2 visitors, 0 click-outs")
    expect(svg.to_html).not_to include("style=")
  end
end
