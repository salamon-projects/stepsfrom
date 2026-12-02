require "rails_helper"

RSpec.describe "Stay22 links to a property's own page" do
  let(:destination) { create(:destination, name: "Rimini Riccione") }
  let(:property) { create(:property, destination:, name: "Hotel Bellevue") }
  let(:listing) do
    create(:listing, property:, generator: "stay22", url: Affiliate::Stay22.listing_url(property, "booking"),
                     ota_status: "matched", ota_hotel_id: "it/hotelbellevue_rimini",
                     canonical_url: "https://www.booking.com/hotel/it/hotelbellevue_rimini.html")
  end
  let(:stay) { Stay.new(check_in: Date.new(2027, 7, 1), check_out: Date.new(2027, 7, 8), adults: 2, children: 1, child_ages: [ 7 ]) }

  around do |example|
    previous = ENV["STAY22_AID"]
    ENV["STAY22_AID"] = "stepsfrom"
    travel_to(Date.new(2027, 1, 1)) { example.run }
  ensure
    ENV["STAY22_AID"] = previous
  end

  def query(url)
    Rack::Utils.parse_query(URI.parse(url).query)
  end

  it "sends a matched listing to Allez with our id, the encoded page and the campaign in underscores" do
    url = Affiliate::LinkBuilder.new(listing).url

    expect(url).to start_with("https://www.stay22.com/allez/booking?aid=stepsfrom&link=https%3A%2F%2Fwww.booking.com%2Fhotel%2Fit%2Fhotelbellevue_rimini.html&")
    expect(query(url)).to eq("aid" => "stepsfrom", "link" => "https://www.booking.com/hotel/it/hotelbellevue_rimini.html",
                             "campaign" => "rimini_riccione")
  end

  it "passes the visitor's dates and guests on" do
    expect(query(Affiliate::LinkBuilder.new(listing, stay).url)).to include(
      "checkin" => "2027-07-01", "checkout" => "2027-07-08", "adults" => "2", "children" => "1", "childrenAges" => "7"
    )
  end

  it "adds the site's id only when hid is switched on" do
    expect(query(Affiliate::LinkBuilder.new(listing).url)).not_to have_key("hid")

    stub_const("Affiliate::Stay22::ALLEZ_DIRECT_PARAMS", %i[link hid])
    expect(query(Affiliate::LinkBuilder.new(listing).url)).to include("hid" => "it/hotelbellevue_rimini", "link" => listing.canonical_url)
  end

  it "keeps searching by name and position until the listing is matched" do
    listing.update!(ota_status: "uncertain", canonical_url: nil, candidate_url: "https://www.booking.com/hotel/it/x.html")

    expect(query(Affiliate::LinkBuilder.new(listing).url)).to include("hotelname" => "Hotel Bellevue", "aid" => "stepsfrom")
    expect(query(Affiliate::LinkBuilder.new(listing).url)).not_to have_key("link")
  end

  it "wraps the matched page in the site's own tracking once a site search replaced Stay22" do
    listing.update!(generator: "search", url: "https://www.booking.com/searchresults.html?ss=Hotel+Bellevue")
    allow(listing.provider_config).to receive(:tracking_template).and_return("https://track.example/?u={url}")

    url = Affiliate::LinkBuilder.new(listing).url
    expect(query(url)).to eq("u" => "https://www.booking.com/hotel/it/hotelbellevue_rimini.html")
  end
end
