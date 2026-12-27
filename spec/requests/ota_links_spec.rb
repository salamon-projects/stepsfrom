require "rails_helper"

# Booking buttons once each site's page for the property is known: matched
# ones open it, missing ones are gone, the rest still search the site.
RSpec.describe "Booking links to a property's own page" do
  let(:destination) { create(:destination, name: "Hvar", sea_name: "Adriatic Sea") }
  let!(:hotel) { create(:property, :direct, destination:, name: "Hotel Riva", distance_to_water_m: 12) }

  let(:dates) { { check_in: (Date.current + 30).iso8601, check_out: (Date.current + 33).iso8601, adults: 2 } }

  around do |example|
    previous = ENV["STAY22_AID"]
    ENV["STAY22_AID"] = "stepsfrom"
    example.run
  ensure
    ENV["STAY22_AID"] = previous
    Rails.configuration.x.ota_hide_unreviewed = { booking: false, expedia: false, agoda: false }
  end

  def automatic(provider, status = "unreviewed", **attributes)
    pages = { "booking" => "https://www.booking.com/hotel/hr/riva.html", "expedia" => "https://www.expedia.com/h1467970.Hotel-Information",
              "agoda" => "https://www.agoda.com/search?selectedproperty=7208156&hotel=7208156" }
    attributes = { canonical_url: pages.fetch(provider), confirmed_at: Time.current }.merge(attributes) if status == "matched"
    create(:listing, property: hotel, provider:, generator: "stay22", url: Affiliate::Stay22.listing_url(hotel, provider),
                     ota_status: status, **attributes)
  end

  def document
    Nokogiri::HTML(response.body)
  end

  def panel
    document.at_css(".booking-panel")
  end

  describe "/go/:id" do
    it "sends a matched listing to its own page through Stay22" do
      listing = automatic("booking", "matched")

      expect { get outbound_path(listing, dates), headers: browser_headers }.to change(OutboundClick, :count).by(1)

      expect(response.location).to start_with("https://www.stay22.com/allez/booking?aid=stepsfrom&link=#{CGI.escape('https://www.booking.com/hotel/hr/riva.html')}&campaign=hvar&checkin=")
    end

    it "sends a listing the site does not have back to the property page without counting a click" do
      listing = automatic("agoda", "missing")

      expect { get outbound_path(listing, dates) }.not_to change(OutboundClick, :count)

      expect(response).to redirect_to(property_path(hotel))
      expect(response.location).not_to include("stay22")
    end

    it "keeps searching by name and position while unreviewed or uncertain" do
      listing = automatic("expedia", "uncertain", candidate_url: "https://www.expedia.com/h1.Hotel-Information")

      get outbound_path(listing, dates)

      expect(response.location).to start_with("https://www.stay22.com/allez/expedia?")
      expect(response.location).to include("hotelname=Hotel+Riva", "lat=", "aid=stepsfrom")
    end

    it "treats a hidden unreviewed listing like a missing one" do
      Rails.configuration.x.ota_hide_unreviewed = { booking: true }
      listing = automatic("booking")

      expect { get outbound_path(listing, dates) }.not_to change(OutboundClick, :count)
      expect(response).to redirect_to(property_path(hotel))
    end
  end

  describe "without dates" do
    it "names the sites and asks for dates, with no link for bots to follow" do
      automatic("booking", "matched")
      automatic("agoda")

      [ property_path(hotel), destination_path(destination), guide_path("hvar-beachfront-hotels") ].each do |path|
        get path

        expect(response.body).not_to include("/go/")
        offers = document.at_css(".offers--undated")
        expect(offers.at_css(".offers__heading").text).to eq("Compare prices on Booking.com and Agoda")
        expect(offers.css(".offers__sites li").size).to eq(2)
        expect(offers.at_css("a.offers__dates")["href"]).to eq("#check_in")
        expect(document.at_css("#check_in")).to be_present
      end
    end

    it "asks for dates when the property's form is sent without them" do
      automatic("booking", "matched")

      get property_path(hotel, check_in: "", check_out: "", adults: 2)
      expect(panel.at_css(".form-error").text).to eq("Choose your check-in and check-out dates first.")

      get property_path(hotel)
      expect(panel.at_css(".form-error")).to be_nil
    end

    it "offers the search of the area only for dates too" do
      listing = automatic("booking", "missing")

      get property_path(hotel)
      expect(panel.at_css(".offers__heading").text).to eq("Search stays near Hotel Riva on Booking.com")
      expect(response.body).not_to include("/go/")

      expect { get nearby_outbound_path(listing), headers: browser_headers }.not_to change(OutboundClick, :count)
      expect(response).to redirect_to(property_path(hotel))
    end
  end

  describe "the booking panel" do
    it "names the only site shown and asks to check prices when it is matched" do
      automatic("booking", "matched")
      automatic("expedia", "missing")
      automatic("agoda", "missing")

      get property_path(hotel, dates)

      expect(panel.at_css(".offers__heading").text).to eq("Check prices on Booking.com")
      expect(panel.css("a.offer__link").map { |link| link.text.squish }).to eq([ "Booking.com Check prices" ])
      expect(panel.text).not_to include("Search on", "Expedia", "Agoda")
    end

    it "names two sites and labels the one still searched" do
      automatic("booking", "matched")
      automatic("expedia", "missing")
      automatic("agoda", "uncertain")

      get property_path(hotel, dates)

      expect(panel.at_css(".offers__heading").text).to eq("Compare prices on Booking.com and Agoda")
      expect(panel.css("a.offer__link").map { |link| link.text.squish }).to eq([ "Booking.com Check prices", "Agoda Search on Agoda" ])
      expect(panel.css(".offers__note").map(&:text)).to include(a_string_including("opens the booking site's search"))
    end

    it "counts three sites when all are shown, matched or not" do
      automatic("booking", "matched")
      automatic("expedia", "matched")
      automatic("agoda", "matched")

      get property_path(hotel, dates)

      expect(panel.at_css(".offers__heading").text).to eq("Compare prices on 3 booking sites")
      expect(panel.css(".offer__cta").map(&:text)).to eq([ "Check prices" ] * 3)
      expect(panel.text).not_to include("opens the booking site's search")
    end

    it "says the buttons look the stay up while none is matched" do
      automatic("booking")
      automatic("expedia", "uncertain")
      automatic("agoda", "missing")

      get property_path(hotel, dates)

      expect(panel.at_css(".offers__heading").text).to eq("Look it up on Booking.com and Expedia")
      expect(panel.css(".offer__cta").map(&:text)).to eq([ "Search on Booking.com", "Search on Expedia" ])
    end

    it "hides unreviewed and uncertain buttons of a site switched to hide them" do
      automatic("booking")
      automatic("expedia", "uncertain")
      automatic("agoda", "matched")
      Rails.configuration.x.ota_hide_unreviewed = { booking: true, expedia: false, agoda: true }

      get property_path(hotel, dates)

      expect(panel.at_css(".offers__heading").text).to eq("Compare prices on Expedia and Agoda")
    end

    it "offers one honest search of the area when no site is known to have the stay" do
      listing = automatic("booking", "missing")
      automatic("expedia", "missing")
      automatic("agoda", "missing")

      get property_path(hotel, dates)

      expect(panel.at_css(".offers__heading").text).to eq("Search stays near Hotel Riva on Booking.com")
      links = panel.css("a.offer__link")
      expect(links.size).to eq(1)
      expect(links.first["href"]).to eq(nearby_outbound_path(listing, dates))
      expect(links.first.text).to include("Search nearby stays")
      expect(panel.text).to include("opens a search of places to stay around it")

      expect { get nearby_outbound_path(listing, dates), headers: browser_headers }.to change(OutboundClick, :count).by(1)
      expect(response.location).to start_with("https://www.stay22.com/allez/booking?")
      expect(response.location).to include("hotelname=Hotel+Riva", "lat=", "lng=", "aid=stepsfrom")
    end

    it "says the stay is not bookable through partners when it has no listing at all" do
      get property_path(hotel, dates)

      expect(panel.text).to include("Not bookable through our partners yet.")
    end
  end

  describe "property cards" do
    it "show the same buttons and heading on destination pages" do
      automatic("booking", "matched")
      automatic("expedia", "missing")
      automatic("agoda")

      get destination_path(destination, dates)

      card = document.at_css(".property-card")
      expect(card.at_css(".offers__heading").text).to eq("Compare prices on Booking.com and Agoda")
      expect(card.css("a.offer__link").size).to eq(2)
    end

    it "show the same buttons and heading on guide pages" do
      automatic("booking", "missing")
      automatic("expedia", "matched")
      automatic("agoda", "missing")

      get guide_path("hvar-beachfront-hotels", dates)

      card = document.at_css(".guide-ranking__list .property-card")
      expect(card.at_css(".offers__heading").text).to eq("Check prices on Expedia")
      expect(card.css("a.offer__link").map { |link| link["href"] }).to eq([ outbound_path(Listing.find_by(provider: "expedia"), dates) ])
    end
  end
end
