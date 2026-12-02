require "rails_helper"
require "rake"

RSpec.describe "ota_links rake tasks" do
  before(:all) do
    Rails.application.load_tasks if Rake::Task.tasks.none? { |task| task.name == "ota_links:status" }
  end

  let(:property) { create(:property, :direct, name: "Hotel Riva") }

  def run(name, *args)
    task = Rake::Task[name]
    task.reenable
    task.invoke(*args)
  end

  def listing(provider, status)
    create(:listing, property:, provider:, generator: "stay22", url: Affiliate::Stay22.listing_url(property, provider), ota_status: status)
  end

  describe "ota_links:status" do
    it "prints per-site counts and exits 1 while a listing is unreviewed" do
      listing("booking", "unreviewed")
      listing("agoda", "missing")

      expect { run("ota_links:status") }
        .to raise_error(SystemExit) { |error| expect(error.status).to eq(1) }
        .and output(/booking\s+1 unreviewed, 0 matched, 0 uncertain, 0 missing.*agoda\s+0 unreviewed, 0 matched, 0 uncertain, 1 missing/m).to_stdout
    end

    it "exits normally once nothing is unreviewed, uncertain ones waiting in the queue" do
      listing("booking", "uncertain")

      expect { run("ota_links:status") }.to output(/Done: no listing is unreviewed/).to_stdout
    end
  end

  describe "ota_links:backfill" do
    it "says no resolver is set up yet and changes nothing" do
      unreviewed = listing("expedia", "unreviewed")

      expect { run("ota_links:backfill", "expedia") }.to output(/expedia: no resolver yet/).to_stdout
      expect(unreviewed.reload).to be_ota_unreviewed
    end
  end
end
