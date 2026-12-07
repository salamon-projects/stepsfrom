require "rails_helper"

RSpec.describe OtaLinks::AuditImport do
  let(:destination) { create(:destination, name: "Hvar") }
  let(:riva) { create(:property, :direct, destination:, name: "Hotel Riva") }
  let(:dalmacija) { create(:property, :direct, destination:, name: "Dalmacija", latitude: GeoHelpers::BASE_LAT + 0.01) }
  let(:file) { Tempfile.new([ "audit", ".csv" ]) }

  let(:headers) do
    %w[priority slug stepsfrom_url name lat lng destination town listing_type badge guides in_sitemap go_id ota
       status confidence provider_id direct_url ota_name distance_m name_sim method evidence candidates checked_at]
  end

  def automatic(property, provider)
    create(:listing, property:, provider:, generator: "stay22", url: Affiliate::Stay22.listing_url(property, provider))
  end

  def row(property, listing, ota, status, confidence, **values)
    { "slug" => property.slug, "name" => property.name, "lat" => property.latitude, "lng" => property.longitude,
      "go_id" => listing&.id || 999_999, "ota" => ota, "status" => status, "confidence" => confidence,
      "checked_at" => "2026-12-02T12:41:45+02:00", **values }
  end

  def write(rows)
    CSV.open(file.path, "w") do |csv|
      csv << headers
      rows.each { |values| csv << headers.map { |header| values[header] } }
    end
    file.path
  end

  let!(:riva_booking) { automatic(riva, "booking") }
  let!(:riva_expedia) { automatic(riva, "expedia") }
  let!(:riva_agoda) { automatic(riva, "agoda") }
  let!(:dalmacija_booking) { automatic(dalmacija, "booking") }
  let!(:dalmacija_agoda) { automatic(dalmacija, "agoda") }
  let!(:dalmacija_expedia) { automatic(dalmacija, "expedia") }

  let(:rows) do
    [
      row(riva, riva_booking, "booking", "matched", "0.85", "provider_id" => "hr/riva",
          "direct_url" => "https://www.booking.com/hotel/hr/riva.html", "ota_name" => "Hotel Riva"),
      row(riva, riva_expedia, "expedia", "matched", "0.70", "provider_id" => "1467970",
          "direct_url" => "https://www.expedia.com/h1467970.Hotel-Information"),
      row(riva, riva_agoda, "agoda", "missing", "0.6"),
      # Mapped by slug: the go_id is another site's listing.
      row(dalmacija, riva_booking, "agoda", "uncertain", "0.3",
          "candidates" => '[{"id": 67403588, "name": "HOTEL DALMACIJA", "sim": 1, "dist": 132}]'),
      row(dalmacija, dalmacija_booking, "booking", "missing", "0.5"),
      row(dalmacija, dalmacija_expedia, "expedia", "blocked", "0.1", "evidence" => "bot wall")
    ]
  end

  it "maps each row to its listing by go_id or slug, with the thresholds" do
    import = described_class.new(write(rows))
    counts = import.call

    expect(riva_booking.reload).to have_attributes(
      ota_status: "matched", ota_hotel_id: "hr/riva", canonical_url: "https://www.booking.com/hotel/hr/riva.html",
      matched_name: "Hotel Riva", match_source: "audit_import", confirmed_at: Time.zone.parse("2026-12-02T12:41:45+02:00")
    )
    expect(riva_expedia.reload).to have_attributes(ota_status: "uncertain", candidate_hotel_id: "1467970",
                                                   candidate_url: "https://www.expedia.com/h1467970.Hotel-Information")
    expect(riva_agoda.reload).to have_attributes(ota_status: "missing")
    expect(dalmacija_agoda.reload).to have_attributes(
      ota_status: "uncertain", candidate_hotel_id: "67403588", distance_m: 132, matched_name: "HOTEL DALMACIJA",
      candidate_url: "https://www.agoda.com/search?selectedproperty=67403588&hotel=67403588"
    )
    expect(dalmacija_booking.reload).to have_attributes(ota_status: "uncertain", candidate_url: nil)
    expect(dalmacija_expedia.reload).to have_attributes(ota_status: "unreviewed", last_error: "bot wall")

    expect(counts).to include("applied" => 6, "booking.matched" => 1, "agoda.missing" => 1, "low_confidence_matches" => 1)
    expect(import.summary).to include("missing (button hidden): booking 0, expedia 0, agoda 1", "6 applied")
  end

  it "gives the same rows when run again" do
    path = write(rows)
    described_class.new(path).call
    before = Listing.order(:id).map(&:attributes)

    counts = described_class.new(path).call

    expect(counts).to include("unchanged" => 6)
    expect(counts["applied"]).to eq(0)
    expect(Listing.order(:id).map(&:attributes)).to eq(before)
  end

  it "never overwrites what an admin set or entered" do
    riva_booking.mark_missing!
    riva_expedia.update!(generator: nil, url: "https://www.expedia.com/h1.Hotel-Information")

    counts = described_class.new(write(rows)).call

    expect(riva_booking.reload).to have_attributes(ota_status: "missing", match_source: "admin")
    expect(riva_expedia.reload).to have_attributes(ota_status: "matched", match_source: "admin", ota_hotel_id: nil)
    expect(counts["admin_kept"]).to eq(2)
  end

  describe "importing an updated audit over an earlier one" do
    let(:riva_page) { "https://www.booking.com/hotel/hr/riva.html" }

    def riva_booking_row(status, confidence, **values)
      row(riva, riva_booking, "booking", status, confidence, "checked_at" => "2026-12-07T16:52:12+02:00", **values)
    end

    it "upgrades rows it imported before: uncertain to matched, a refreshed match, uncertain to missing" do
      described_class.new(write(rows)).call
      expect([ riva_expedia, dalmacija_booking, dalmacija_agoda ].map { |listing| listing.reload.ota_status })
        .to eq(%w[uncertain uncertain uncertain])

      updated = [
        riva_booking_row("matched", "0.95", "provider_id" => "hr/riva-hvar",
                         "direct_url" => "https://www.booking.com/hotel/hr/riva-hvar.html", "ota_name" => "Riva Hvar"),
        row(riva, riva_expedia, "expedia", "matched", "0.85", "provider_id" => "1467970",
            "direct_url" => "https://www.expedia.com/h1467970.Hotel-Information"),
        row(dalmacija, dalmacija_booking, "booking", "missing", "0.6"),
        row(dalmacija, dalmacija_agoda, "agoda", "matched", "0.9", "provider_id" => "67403588",
            "direct_url" => "https://www.agoda.com/search?selectedproperty=67403588&hotel=67403588")
      ]
      counts = described_class.new(write(updated)).call

      expect(riva_booking.reload).to have_attributes(
        ota_status: "matched", ota_hotel_id: "hr/riva-hvar", canonical_url: "https://www.booking.com/hotel/hr/riva-hvar.html",
        confidence: BigDecimal("0.95"), matched_name: "Riva Hvar", confirmed_at: Time.zone.parse("2026-12-07T16:52:12+02:00")
      )
      expect(riva_expedia.reload).to have_attributes(ota_status: "matched", ota_hotel_id: "1467970", candidate_url: nil,
                                                     canonical_url: "https://www.expedia.com/h1467970.Hotel-Information")
      expect(dalmacija_booking.reload).to have_attributes(ota_status: "missing")
      expect(dalmacija_agoda.reload).to have_attributes(ota_status: "matched", ota_hotel_id: "67403588", candidate_hotel_id: nil)
      expect(counts).to include("applied" => 4)
    end

    it "keeps a match the audit now calls uncertain when the row points at the same page" do
      described_class.new(write(rows.first(1))).call
      before = riva_booking.reload.attributes

      counts = described_class.new(write([ riva_booking_row("uncertain", "0.6", "provider_id" => "hr/riva",
                                                            "direct_url" => riva_page) ])).call

      expect(riva_booking.reload.attributes).to eq(before)
      expect(riva_booking).to have_attributes(ota_status: "matched", canonical_url: riva_page)
      expect(counts).to include("matches_kept" => 1)
      expect(counts["applied"]).to eq(0)
    end

    it "applies an uncertain row with another page, or none, over an earlier match" do
      described_class.new(write(rows.first(1))).call

      described_class.new(write([ riva_booking_row("uncertain", "0.5", "direct_url" => "https://www.booking.com/hotel/hr/riva-2.html") ])).call
      expect(riva_booking.reload).to have_attributes(ota_status: "uncertain", canonical_url: nil, ota_hotel_id: nil,
                                                     candidate_url: "https://www.booking.com/hotel/hr/riva-2.html")

      described_class.new(write(rows.first(1))).call
      described_class.new(write([ riva_booking_row("uncertain", "0.4") ])).call
      expect(riva_booking.reload).to have_attributes(ota_status: "uncertain", canonical_url: nil, candidate_url: nil)
    end

    it "does not keep a match for a property renamed since" do
      described_class.new(write(rows.first(1))).call
      riva.update_columns(name: "Hotel Riva Hvar")

      described_class.new(write([ riva_booking_row("uncertain", "0.6", "name" => "Hotel Riva", "direct_url" => riva_page) ])).call

      expect(riva_booking.reload).to have_attributes(ota_status: "uncertain", candidate_url: riva_page, canonical_url: nil)
    end

    it "never overwrites what an admin confirmed, pasted or marked" do
      described_class.new(write(rows)).call
      riva_expedia.reload.confirm!
      dalmacija_agoda.reload.paste!("https://www.agoda.com/search?selectedproperty=1234&hotel=1234")
      dalmacija_booking.reload.mark_missing!
      before = Listing.order(:id).map(&:attributes)

      updated = [
        row(riva, riva_expedia, "expedia", "missing", "0.9"),
        row(dalmacija, dalmacija_agoda, "agoda", "matched", "0.9", "provider_id" => "67403588"),
        row(dalmacija, dalmacija_booking, "booking", "matched", "0.9", "direct_url" => "https://www.booking.com/hotel/hr/dalmacija.html")
      ]
      counts = described_class.new(write(updated)).call

      expect(Listing.order(:id).map(&:attributes)).to eq(before)
      expect(counts).to include("admin_kept" => 3)
    end
  end

  it "sends a match made for another name or point to the queue" do
    path = write(rows.first(1))
    riva.update!(name: "Hotel Riva Hvar")

    described_class.new(path).call

    expect(riva_booking.reload).to have_attributes(ota_status: "uncertain", candidate_hotel_id: "hr/riva", canonical_url: nil)
  end

  it "counts rows without a listing" do
    counts = described_class.new(write([ row(riva, nil, "booking", "matched", "0.9").merge("slug" => "gone") ])).call

    expect(counts["not_found"]).to eq(1)
  end
end
