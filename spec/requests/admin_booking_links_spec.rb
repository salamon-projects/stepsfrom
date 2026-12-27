require "rails_helper"

RSpec.describe "Admin booking links" do
  # Not a guide's destination, so only clicks order the queue.
  let(:destination) { create(:destination, name: "Demo Coast") }
  let!(:riva) { create(:property, :direct, destination:, name: "Hotel Riva") }
  let!(:quiet) { create(:property, :direct, destination:, name: "Quiet Rooms") }

  before { sign_in_admin }

  def automatic(property, provider, status = "unreviewed", **attributes)
    create(:listing, property:, provider:, generator: "stay22", url: Affiliate::Stay22.listing_url(property, provider),
                     ota_status: status, **attributes)
  end

  def rows
    Nokogiri::HTML(response.body).css(".ota-queue tbody tr")
  end

  it "lists guide stays first, then the most clicked, with a cell per site and counters" do
    clicked = automatic(quiet, "booking")
    automatic(riva, "booking", "uncertain", candidate_url: "https://www.booking.com/hotel/hr/riva.html", confidence: 0.75)
    automatic(riva, "agoda", "matched", canonical_url: "https://www.agoda.com/search?selectedproperty=1&hotel=1", matched_name: "Riva", distance_m: 41)
    OutboundClick.create!(listing: clicked, property: quiet, provider: "booking")

    get admin_booking_links_path
    expect(rows.map { |row| row.at_css("td a").text }).to eq([ "Quiet Rooms", "Hotel Riva" ])

    allow(OtaLinks).to receive(:guide_property_ids).and_return([ riva.id ])
    get admin_booking_links_path
    expect(rows.map { |row| row.at_css("td a").text }).to eq([ "Hotel Riva", "Quiet Rooms" ])
    expect(rows.first.text).to include("Guide #1")

    riva_row = rows.find { |row| row.text.include?("Hotel Riva") }
    expect(riva_row.css("td.ota-cell").map { |cell| cell.at_css(".ota-status")&.text }).to eq([ "Uncertain", nil, "Matched" ])
    candidate = riva_row.at_css("a[href='https://www.booking.com/hotel/hr/riva.html']")
    expect(candidate["target"]).to eq("_blank")
    expect(riva_row.text).to include("Riva", "41 m")
    expect(response.body).not_to include("/go/")

    counters = Nokogiri::HTML(response.body).css(".ota-counts tbody tr").map { |row| row.css("th, td").map(&:text) }
    expect(counters.first.first(5)).to eq([ "Booking.com", "1", "0", "1", "0" ])
  end

  it "filters by site, status and confidence, strong candidates first" do
    automatic(riva, "booking", "uncertain", candidate_url: "https://www.booking.com/hotel/hr/a.html", confidence: 0.35)
    automatic(quiet, "booking", "uncertain", candidate_url: "https://www.booking.com/hotel/hr/b.html", confidence: 0.75)
    automatic(quiet, "agoda", "missing")

    get admin_booking_links_path(ota: "booking", status: "uncertain")
    expect(rows.map { |row| row.at_css("td a").text }).to eq([ "Quiet Rooms", "Hotel Riva" ])

    get admin_booking_links_path(ota: "booking", status: "uncertain", min_confidence: "0.7")
    expect(rows.map { |row| row.at_css("td a").text }).to eq([ "Quiet Rooms" ])

    get admin_booking_links_path(ota: "agoda", status: "missing")
    expect(rows.map { |row| row.at_css("td a").text }).to eq([ "Quiet Rooms" ])
  end

  it "confirms a candidate, recording who and the stay's name and position" do
    listing = automatic(riva, "booking", "uncertain", candidate_hotel_id: "hr/riva", candidate_url: "https://www.booking.com/hotel/hr/riva.html")

    patch confirm_admin_booking_link_path(listing), headers: { "Referer" => admin_booking_links_path(status: "uncertain") }

    expect(response).to redirect_to(admin_booking_links_path(status: "uncertain"))
    expect(listing.reload).to have_attributes(ota_status: "matched", ota_hotel_id: "hr/riva", canonical_url: "https://www.booking.com/hotel/hr/riva.html",
                                              match_source: "admin", confirmed_by: "admin", name_snapshot: "Hotel Riva",
                                              candidate_url: nil, confirmed_at: be_present)
  end

  it "saves a pasted page in its clean form and refuses anything else" do
    listing = automatic(riva, "expedia")

    patch paste_admin_booking_link_path(listing), params: { url: "https://www.expedia.de/Hvar-Hotels-Riva.h1467970.Hotel-Information?chkin=1" }
    expect(listing.reload).to have_attributes(ota_status: "matched", ota_hotel_id: "1467970",
                                              canonical_url: "https://www.expedia.com/h1467970.Hotel-Information", generator: "stay22")

    patch paste_admin_booking_link_path(listing), params: { url: "https://www.expedia.com/Hotel-Search?destination=Hvar" }
    expect(flash[:alert]).to include("not a Expedia property page")
    expect(listing.reload.ota_hotel_id).to eq("1467970")
  end

  it "marks a stay missing from a site, and resets it for another look" do
    listing = automatic(riva, "agoda", "uncertain", candidate_url: "https://www.agoda.com/search?selectedproperty=1&hotel=1")

    patch missing_admin_booking_link_path(listing)
    expect(listing.reload).to have_attributes(ota_status: "missing", match_source: "admin")
    dates = { check_in: (Date.current + 30).iso8601, check_out: (Date.current + 33).iso8601, adults: 2 }
    get property_path(riva, dates)
    expect(Nokogiri::HTML(response.body).css("a.offer__link").map { |link| link["href"] }).to eq([ nearby_outbound_path(listing, dates) ])

    patch reset_admin_booking_link_path(listing)
    expect(listing.reload).to have_attributes(ota_status: "unreviewed", match_source: nil, candidate_url: nil)
  end

  it "keeps the admin's decision when the audit is imported again" do
    listing = automatic(riva, "booking")
    patch paste_admin_booking_link_path(listing), params: { url: "https://www.booking.com/hotel/hr/riva.html" }

    file = Tempfile.new([ "audit", ".csv" ])
    CSV.open(file.path, "w") do |csv|
      csv << %w[slug name lat lng go_id ota status confidence direct_url checked_at]
      csv << [ riva.slug, riva.name, riva.latitude, riva.longitude, listing.id, "booking", "missing", "0.9", nil, nil ]
    end
    OtaLinks::AuditImport.new(file.path).call

    expect(listing.reload).to have_attributes(ota_status: "matched", canonical_url: "https://www.booking.com/hotel/hr/riva.html")
  end

  it "is only for admins" do
    listing = automatic(riva, "booking")
    delete admin_logout_path

    patch missing_admin_booking_link_path(listing)

    expect(response).to redirect_to(admin_login_path)
    expect(listing.reload).to be_ota_unreviewed
  end
end
