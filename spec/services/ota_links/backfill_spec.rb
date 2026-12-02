require "rails_helper"

RSpec.describe OtaLinks::Backfill do
  let(:property) { create(:property, :direct, name: "Hotel Riva") }
  let!(:listing) { create(:listing, :agoda, property:, generator: "stay22", url: Affiliate::Stay22.listing_url(property, "agoda")) }

  def resolver(&block)
    Class.new(OtaLinks::Resolver) do
      define_method(:resolve, &block)
      def source = "resolver_agoda"
    end.new
  end

  it "does nothing for a site without a resolver" do
    expect(described_class.new("agoda").call).to be_nil
    expect(listing.reload).to be_ota_unreviewed
  end

  it "saves a match with its page and the property's name and position" do
    found = resolver { |_| OtaLinks::Resolver::Result.new(status: "matched", hotel_id: "7208156", name: "Hotel Riva", confidence: 0.99) }

    expect(described_class.new("agoda", resolver: found).call).to eq("matched" => 1)
    expect(listing.reload).to have_attributes(ota_status: "matched", ota_hotel_id: "7208156", match_source: "resolver_agoda",
                                              canonical_url: "https://www.agoda.com/search?selectedproperty=7208156&hotel=7208156",
                                              name_snapshot: "Hotel Riva")
  end

  it "leaves a generic name uncertain with its candidate" do
    generic = resolver { |_| OtaLinks::Resolver::Result.new(status: "uncertain", hotel_id: "1", evidence: "generic name") }

    described_class.new("agoda", resolver: generic).call

    expect(listing.reload).to have_attributes(ota_status: "uncertain", candidate_hotel_id: "1", evidence: "generic name")
  end

  it "never marks a listing missing when the lookup fails, and stops after too many failures in a row" do
    others = create_list(:property, 9, :direct).map do |other|
      create(:listing, :agoda, property: other, generator: "stay22", url: Affiliate::Stay22.listing_url(other, "agoda"))
    end
    calls = 0
    blocked = resolver { |_| calls += 1; raise OtaLinks::Resolver::LookupFailed, "429 Too Many Requests" }

    counts = described_class.new("agoda", resolver: blocked).call

    expect(counts).to eq("failed" => 9, "aborted" => 1)
    expect(calls).to eq(9)
    failed = ([ listing ] + others).map(&:reload).select { |row| row.last_error.present? }
    expect(failed.size).to eq(9)
    expect(failed).to all(have_attributes(ota_status: "unreviewed", check_attempts: 1, next_check_at: be > Time.current))
  end

  it "skips listings an admin set and those not yet due again" do
    listing.mark_missing!
    timed_out = resolver { |_| raise Timeout::Error }

    expect(described_class.new("agoda", resolver: timed_out).call).to eq({})
  end
end
