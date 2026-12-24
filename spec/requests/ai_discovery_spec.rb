require "rails_helper"

RSpec.describe "Pages for search engines and AI assistants" do
  let(:destination) { create(:destination, name: "Lloret de Mar & Tossa", country_code: "ES", sea_name: "Mediterranean Sea") }

  before do
    create(:property, :direct, destination:, name: "Hotel Riva")
    create(:property, :direct, destination:, name: "Hotel Mar")
    create(:property, :near, destination:, name: "Apartments Sol")
    create(:property, :walkable, destination:, name: "Villa Pins")
    create(:property, :direct, destination:, name: "Kamp Dolac", kind: "camp_site")
    destination.import_runs.create!(source: "osm", status: "succeeded", finished_at: Time.utc(2026, 12, 20, 9))
  end

  it "sums a destination up in sentences with its figures and when it was measured" do
    get destination_path(destination)

    facts = Nokogiri::HTML(response.body).at_css(".masthead__facts").text.squish
    expect(facts).to eq(
      "Of the 4 stays we list in Lloret de Mar & Tossa, 2 are verified beachfront: within 50 m of the Mediterranean Sea, " \
      "no road in between and a mapped beach at the door. The others: 1 steps from the water (up to 100 m) and " \
      "1 a short walk away (up to 300 m). Measured against OpenStreetMap data on 20 December 2026."
    )
  end

  it "serves llms.txt with the method and every destination's figures" do
    get "/llms.txt"

    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("text/plain")
    expect(response.body).to start_with("# StepsFrom\n")
    expect(response.body).to include("Verified beachfront: within 50 m",
                                     "- [Lloret de Mar & Tossa, Spain](http://www.example.com/destinations/#{destination.slug}): " \
                                     "4 stays listed, 2 verified beachfront, 0 right on the water without a beach, measured 2026-12-20",
                                     "[How we verify](http://www.example.com/how-we-verify)")
    expect(response.body).not_to include("&amp;")
  end

  it "puts every llms.txt list item on its own line, with blank lines around headings" do
    create(:property, :direct, destination: create(:destination, name: "Hvar", slug: "hvar", country_code: "HR"))
    create(:property, :direct, destination: create(:destination, name: "Chania Coast", slug: "chania-coast", country_code: "GR"))

    get "/llms.txt"

    lines = response.body.lines(chomp: true)
    expect(lines.grep(%r{\A- \[[^\]]+\]\(http://www\.example\.com/beachfront/[a-z]+\)\z}).size).to eq(3)
    expect(lines.grep(%r{\A- \[[^\]]+\]\(http://www\.example\.com/guides/}).size).to eq(2)
    expect(response.body.scan("](").size).to eq(lines.count { |line| line.start_with?("- [") })
    lines.each_index.select { |index| lines[index].start_with?("## ") }.each do |index|
      expect([ lines[index - 1], lines[index + 1] ]).to eq([ "", "" ])
    end
  end

  it "serves the IndexNow key" do
    get "/indexnow-key.txt"

    expect(response.body).to eq(Indexnow.key)
    expect(Indexnow.key).to match(/\A\h{32}\z/)
  end
end
