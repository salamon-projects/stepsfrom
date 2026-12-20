require "rails_helper"

RSpec.describe Indexnow do
  it "posts the URLs with the key and its location" do
    stub = stub_request(:post, "https://api.indexnow.org/indexnow").with do |request|
      body = JSON.parse(request.body)
      body == { "host" => "stepsfrom.com", "key" => described_class.key, "keyLocation" => "https://stepsfrom.com/indexnow-key.txt",
                "urlList" => %w[https://stepsfrom.com/ https://stepsfrom.com/destinations/hvar] }
    end.to_return(status: 202)

    described_class.submit(%w[https://stepsfrom.com/ https://stepsfrom.com/destinations/hvar https://stepsfrom.com/])

    expect(stub).to have_been_requested
  end

  it "raises when a batch is refused" do
    stub_request(:post, "https://api.indexnow.org/indexnow").to_return(status: 403, body: "key not valid")

    expect { described_class.submit(%w[https://stepsfrom.com/]) }.to raise_error(Indexnow::Error, /403.*key not valid/)
  end
end

RSpec.describe IndexnowUrls do
  let(:destination) { create(:destination, name: "Hvar") }
  let!(:old) { create(:property, :direct, destination:, name: "Hotel Old") }
  let!(:other_destination) { create(:destination, name: "Brela", country_code: "HR") }
  let!(:elsewhere) { create(:property, :near, destination: other_destination, name: "Villa Brela") }

  before do
    create(:property, :hidden, :direct, destination:, name: "Hotel Hidden")
    [ old, elsewhere ].each { |property| property.update_columns(updated_at: 3.days.ago) && property.waterfront.update_columns(updated_at: 3.days.ago) }
    [ destination, other_destination ].each { |record| record.update_columns(updated_at: 3.days.ago) }
  end

  it "lists every sitemap page on the first run" do
    urls = described_class.new.urls

    expect(urls).to include("https://stepsfrom.com/", "https://stepsfrom.com/beachfront/croatia",
                            "https://stepsfrom.com/destinations/#{destination.slug}", "https://stepsfrom.com/properties/#{old.slug}",
                            "https://stepsfrom.com/properties/#{elsewhere.slug}")
    expect(urls.grep(/hotel-hidden/)).to be_empty
  end

  it "lists only what changed since, with the pages that show it" do
    fresh = create(:property, :direct, destination:, name: "Hotel Fresh")

    urls = described_class.new(since: 1.day.ago).urls

    expect(urls).to contain_exactly("https://stepsfrom.com/", "https://stepsfrom.com/beachfront/croatia",
                                    "https://stepsfrom.com/destinations/#{destination.slug}",
                                    "https://stepsfrom.com/guides/hvar-beachfront-hotels",
                                    "https://stepsfrom.com/properties/#{fresh.slug}")
  end

  it "lists nothing when nothing changed" do
    expect(described_class.new(since: 1.day.ago).urls).to eq([])
  end
end

RSpec.describe IndexnowJob do
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }

  before { allow(Rails).to receive(:cache).and_return(cache) }

  it "does nothing outside production" do
    expect(Indexnow).not_to receive(:submit)

    described_class.perform_now
  end

  it "submits everything first, then what changed, remembering when it last succeeded" do
    allow(Indexnow).to receive(:enabled?).and_return(true)
    destination = create(:destination)
    create(:property, :direct, destination:)
    submitted = []
    allow(Indexnow).to receive(:submit) { |urls| submitted << urls }

    described_class.perform_now
    travel 1.day do
      described_class.perform_now
    end

    expect(submitted.size).to eq(1)
    expect(submitted.first).to include("https://stepsfrom.com/destinations/#{destination.slug}")
    expect(cache.read(IndexnowJob::LAST_RUN_KEY)).to be_within(5.seconds).of(1.day.from_now)
  end

  it "keeps the last run when the submission fails, to send the same pages next time" do
    allow(Indexnow).to receive(:enabled?).and_return(true)
    create(:property, :direct)
    allow(Indexnow).to receive(:submit).and_raise(Indexnow::Error, "HTTP 429")

    expect { described_class.perform_now }.to raise_error(Indexnow::Error)
    expect(cache.read(IndexnowJob::LAST_RUN_KEY)).to be_nil
  end
end
