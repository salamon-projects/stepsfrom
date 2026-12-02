require "rails_helper"

RSpec.describe OtaLinks::Invalidation do
  let(:property) { create(:property, :direct, name: "Hotel Riva") }
  let!(:booking) do
    create(:listing, property:, generator: "stay22", url: "https://www.stay22.com/allez/booking?hotelname=Hotel+Riva",
                     ota_status: "matched", ota_hotel_id: "hr/riva", canonical_url: "https://www.booking.com/hotel/hr/riva.html",
                     confirmed_at: 1.day.ago, match_source: "audit_import", name_snapshot: "Hotel Riva",
                     lat_snapshot: property.latitude, lng_snapshot: property.longitude)
  end
  let!(:agoda) do
    create(:listing, :agoda, property:, generator: "stay22", url: "https://www.stay22.com/allez/agoda?hotelname=Hotel+Riva",
                             ota_status: "missing", match_source: "audit_import", name_snapshot: "Hotel Riva",
                             lat_snapshot: property.latitude, lng_snapshot: property.longitude)
  end
  let!(:entered) { create(:listing, :expedia, property:) }

  def move(metres)
    property.update!(lonlat: Geo.point(lon: property.longitude, lat: property.latitude + (metres / 111_195.0)))
  end

  it "keeps matches when the property moves less than 30 m" do
    move(20)

    expect(booking.reload).to have_attributes(ota_status: "matched", canonical_url: "https://www.booking.com/hotel/hr/riva.html")
    expect(agoda.reload).to be_ota_missing
  end

  it "sends a match back to the queue, keeping its page as the candidate, when the property moves further" do
    move(45)

    expect(booking.reload).to have_attributes(ota_status: "uncertain", candidate_hotel_id: "hr/riva",
                                              candidate_url: "https://www.booking.com/hotel/hr/riva.html",
                                              canonical_url: nil, confirmed_at: nil)
    expect(booking).not_to be_confirmed
    expect(agoda.reload).to be_ota_unreviewed
  end

  it "does the same when the property is renamed, but leaves listings an admin entered" do
    property.update!(name: "Hotel Riva Hvar")

    expect(booking.reload).to be_ota_uncertain
    expect(agoda.reload).to be_ota_unreviewed
    expect(entered.reload).to have_attributes(ota_status: "matched", match_source: "admin")
  end

  it "measures from the point the match was made for, so small moves add up" do
    move(20)
    move(20)

    expect(booking.reload).to be_ota_uncertain
  end
end
