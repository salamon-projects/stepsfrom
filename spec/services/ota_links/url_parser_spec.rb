require "rails_helper"

RSpec.describe OtaLinks::UrlParser do
  def parse(ota, input)
    described_class.parse(ota, input)&.to_h
  end

  describe "Booking.com" do
    it "keeps the country and slug, dropping language, affiliate and stay parameters" do
      url = "https://www.booking.com/hotel/hr/fontana.en-gb.html?aid=304142&label=gen173&sid=abc&checkin=2027-06-01"

      expect(parse("booking", url)).to eq(hotel_id: "hr/fontana", url: "https://www.booking.com/hotel/hr/fontana.html")
    end

    it "accepts underscores and capitals in the slug, other Booking hosts and the bare id" do
      expect(parse("booking", "http://Booking.com/hotel/IT/hotelbellevue_rimini.html")&.fetch(:hotel_id)).to eq("it/hotelbellevue_rimini")
      expect(parse("booking", "https://secure.booking.com/hotel/gr/silva-beach-hotel.de.html")&.fetch(:hotel_id)).to eq("gr/silva-beach-hotel")
      expect(parse("booking", "hr/meteor")).to eq(hotel_id: "hr/meteor", url: "https://www.booking.com/hotel/hr/meteor.html")
    end

    it "rejects searches, regions and other sites" do
      expect(parse("booking", "https://www.booking.com/searchresults.html?ss=Hvar")).to be_nil
      expect(parse("booking", "https://www.booking.com/region/hr/hvar.html")).to be_nil
      expect(parse("booking", "https://www.booking.com.evil.example/hotel/hr/fontana.html")).to be_nil
      expect(parse("booking", "javascript:alert(1)//booking.com/hotel/hr/x.html")).to be_nil
      expect(parse("booking", "")).to be_nil
    end
  end

  describe "Expedia" do
    it "takes the h id from any Expedia domain and slug" do
      expect(parse("expedia", "https://www.expedia.co.uk/Hvar-Hotels-Riva.h1467970.Hotel-Information?chkin=2027-06-01"))
        .to eq(hotel_id: "1467970", url: "https://www.expedia.com/h1467970.Hotel-Information")
      expect(parse("expedia", "https://www.expedia.com/h1611262.Hotel-Information")&.fetch(:hotel_id)).to eq("1611262")
      expect(parse("expedia", "1218105")&.fetch(:hotel_id)).to eq("1218105")
    end

    it "rejects searches and travel guides" do
      expect(parse("expedia", "https://www.expedia.com/Hotel-Search?destination=Hvar")).to be_nil
      expect(parse("expedia", "https://www.expedia.com/Hvar.d6051326.Travel-Guide-Hotels")).to be_nil
      expect(parse("expedia", "https://www.booking.com/h1467970.Hotel-Information")).to be_nil
    end
  end

  describe "Agoda" do
    it "takes the property id from selectedproperty, hotel_id or hotel, or a bare number" do
      clean = "https://www.agoda.com/search?selectedproperty=7208156&hotel=7208156"
      expect(parse("agoda", "https://www.agoda.com/search?city=1234&selectedproperty=7208156&cid=99"))
        .to eq(hotel_id: "7208156", url: clean)
      expect(parse("agoda", "https://www.agoda.com/partners/partnersearch.aspx?hotel_id=7208156")&.fetch(:url)).to eq(clean)
      expect(parse("agoda", "https://www.agoda.com/search?hotel=7208156")&.fetch(:url)).to eq(clean)
      expect(parse("agoda", " 7208156 ")&.fetch(:url)).to eq(clean)
    end

    it "rejects a city search without a property" do
      expect(parse("agoda", "https://www.agoda.com/search?city=1234")).to be_nil
      expect(parse("agoda", "https://www.agoda.com/hotel-riva/hotel/hvar-hr.html")).to be_nil
    end
  end

  it "knows nothing of other sites" do
    expect(parse("vrbo", "https://www.vrbo.com/123")).to be_nil
  end
end
