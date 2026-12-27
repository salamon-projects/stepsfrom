require "rails_helper"

RSpec.describe "Outbound clicks" do
  let(:listing) { create(:listing, url: "https://www.booking.com/hotel/hr/sample.html") }
  let(:check_in) { Date.current + 30 }
  let(:dates) { { check_in: check_in.iso8601, check_out: (check_in + 3).iso8601, adults: 2 } }

  it "logs the click and redirects with the stay filled in" do
    expect {
      get outbound_path(listing, check_in: check_in.iso8601, check_out: (check_in + 3).iso8601, adults: 2),
          headers: browser_headers("http://www.example.com/destinations/makarska?sort=price")
    }.to change(OutboundClick, :count).by(1)

    expect(response).to have_http_status(:found)
    expect(response.location).to start_with("https://www.booking.com/hotel/hr/sample.html?")
    expect(response.location).to include("checkin=#{check_in.iso8601}")
    expect(response.headers["X-Robots-Tag"]).to include("noindex")

    click = OutboundClick.last
    expect(click).to have_attributes(listing:, property: listing.property, provider: "booking", check_in:,
                                     adults: 2, source_path: "/destinations/makarska")
  end

  it "passes children and their ages on" do
    get outbound_path(listing, check_in: check_in.iso8601, check_out: (check_in + 3).iso8601, adults: 2,
                               children: 1, child_ages: [ 7 ]), headers: browser_headers

    expect(response.location).to include("group_children=1", "age=7")
    expect(OutboundClick.last.children).to eq(1)
  end

  it "sends a link without valid dates back to the property page, uncounted" do
    [ {}, { check_in: "", check_out: "" }, { check_in: check_in.iso8601, check_out: (check_in - 1).iso8601, adults: 2 } ].each do |params|
      expect { get outbound_path(listing, params), headers: browser_headers }.not_to change(OutboundClick, :count)
      expect(response).to redirect_to(property_path(listing.property))
      expect(response.headers["X-Robots-Tag"]).to include("noindex")
    end
  end

  it "redirects but does not count a click that did not come from one of our pages" do
    expect { get outbound_path(listing, dates), headers: browser_headers("https://elsewhere.example/page") }
      .not_to change(OutboundClick, :count)
    expect { get outbound_path(listing, dates), headers: browser_headers.except("Referer") }.not_to change(OutboundClick, :count)

    expect(response.location).to start_with("https://www.booking.com/hotel/hr/sample.html?")
  end

  it "redirects but does not count a click by a script or crawler" do
    [ browser_headers.merge("User-Agent" => "python-requests/2.32.3"),
      browser_headers.except("Accept-Language"),
      browser_headers.except("Sec-Fetch-Mode") ].each do |headers|
      expect { get outbound_path(listing, dates), headers: }.not_to change(OutboundClick, :count)
      expect(response).to have_http_status(:found)
    end
  end

  it "records whether the link was marked by the page's script, and redirects both the same way" do
    get outbound_path(listing, dates.merge(marked: 1)), headers: browser_headers
    expect(OutboundClick.last.marked).to be(true)
    marked_location = response.location

    get outbound_path(listing, dates), headers: browser_headers
    expect(OutboundClick.last.marked).to be(false)
    expect(response.location).to eq(marked_location)
    expect(marked_location).not_to include("marked")
  end

  it "loads the script that marks the links on public pages" do
    get root_path

    expect(response.body).to match(%r{<script src="/assets/outbound_links[^"]*\.js"})
  end

  it "returns 404 for inactive listings" do
    listing.update!(active: false)

    get outbound_path(listing)

    expect(response).to have_http_status(:not_found)
  end

  it "sends automatic Stay22 listings through Stay22 with our affiliate id" do
    stub_const("ENV", ENV.to_h.merge("STAY22_AID" => "stepsfrom"))
    property = create(:property, name: "Hotel Riva")
    stay22 = create(:listing, property:, provider: "expedia", generator: "stay22",
                                     url: Affiliate::Stay22.listing_url(property, "expedia"))

    get outbound_path(stay22, check_in: check_in.iso8601, check_out: (check_in + 3).iso8601, adults: 2),
        headers: browser_headers

    expect(response.location).to start_with("https://www.stay22.com/allez/expedia?")
    expect(response.location).to include("aid=stepsfrom", "hotelname=Hotel+Riva", "checkin=#{check_in.iso8601}")
    expect(OutboundClick.last).to have_attributes(listing: stay22, provider: "expedia")
  end
end
