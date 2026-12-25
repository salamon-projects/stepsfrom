require "rails_helper"

RSpec.describe Analytics::Report do
  describe ".source_kind" do
    it "groups referring hosts by kind of site" do
      expect(%w[www.google.com google.de www.google.com.hr bing.com duckduckgo.com search.brave.com].map { described_class.source_kind(_1) })
        .to all(eq("search"))
      expect(%w[chatgpt.com gemini.google.com www.perplexity.ai claude.ai].map { described_class.source_kind(_1) }).to all(eq("ai"))
      expect(%w[l.facebook.com t.co www.reddit.com out.reddit.com].map { described_class.source_kind(_1) }).to all(eq("social"))
      expect(%w[example.com notgoogle.example bingo.com tco.example].map { described_class.source_kind(_1) }).to all(eq("other"))
    end
  end

  describe "#timeline" do
    let(:now) { Time.utc(2026, 12, 20, 18, 30) }

    it "has one bucket per hour for the last 24 hours" do
      PageView.create!(occurred_at: Time.utc(2026, 12, 20, 9, 15), path: "/", visitor_hash: "a")
      PageView.create!(occurred_at: Time.utc(2026, 12, 20, 9, 45), path: "/", visitor_hash: "a")
      OutboundClick.create!(provider: "viator", source_path: "/", created_at: Time.utc(2026, 12, 20, 9, 50))

      buckets = described_class.new(days: 1, now:).timeline

      expect(buckets.size).to eq(25)
      expect(buckets.first.starts_at).to eq(Time.utc(2026, 12, 19, 18))
      nine = buckets.find { |bucket| bucket.starts_at == Time.utc(2026, 12, 20, 9) }
      expect([ nine.views, nine.visitors, nine.clicks ]).to eq([ 2, 1, 1 ])
      expect(buckets.sum(&:views)).to eq(2)
    end

    it "has one bucket per UTC day, oldest first, otherwise" do
      buckets = described_class.new(days: 7, now:).timeline

      expect(buckets.map(&:starts_at)).to eq((Date.new(2026, 12, 13)..Date.new(2026, 12, 20)).to_a)
    end
  end

  it "counts marked and unmarked click-outs per day, leaving out those from before the mark" do
    { true => 1, false => 2, nil => 3 }.each do |marked, count|
      count.times { OutboundClick.create!(provider: "booking", source_path: "/", marked:, created_at: Time.utc(2026, 12, 20, 9)) }
    end
    OutboundClick.create!(provider: "booking", source_path: "/", marked: true, created_at: Time.utc(2026, 12, 19, 9))
    OutboundClick.create!(provider: "booking", source_path: "/", created_at: Time.utc(2026, 12, 18, 9))

    rows = described_class.new(days: 7, now: Time.utc(2026, 12, 20, 18)).marked_clicks

    expect(rows.map(&:to_h)).to eq([ { date: Date.new(2026, 12, 20), marked: 1, unmarked: 2 },
                                     { date: Date.new(2026, 12, 19), marked: 1, unmarked: 0 } ])
  end

  it "compares with the period of the same length before" do
    previous = described_class.new(days: 30, now: Time.utc(2026, 12, 20)).previous

    expect([ previous.from, previous.to ]).to eq([ Time.utc(2026, 10, 21), Time.utc(2026, 11, 20) ])
  end
end
