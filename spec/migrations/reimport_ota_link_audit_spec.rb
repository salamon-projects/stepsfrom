require "rails_helper"
require Rails.root.join("db/migrate/20261207120000_reimport_ota_link_audit")

RSpec.describe ReimportOtaLinkAudit do
  include ActiveJob::TestHelper

  it "enqueues the audit import in production" do
    allow(Rails.env).to receive(:production?).and_return(true)

    expect { described_class.new.up }.to have_enqueued_job(OtaLinkImportJob)
  end

  it "imports right away elsewhere" do
    allow(OtaLinkImportJob).to receive(:perform_now)

    described_class.new.up

    expect(OtaLinkImportJob).to have_received(:perform_now)
  end
end
