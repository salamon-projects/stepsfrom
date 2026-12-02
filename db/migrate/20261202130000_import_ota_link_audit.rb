# Loads the booking-site link audit (db/data/ota_link_audit.csv) into the
# listings once on deploy. The import is idempotent and never overwrites what
# an admin set, so it can also be run again by hand (bin/rails
# ota_links:import). In production it runs as a job so the new version is not
# held back while thousands of rows are written.
class ImportOtaLinkAudit < ActiveRecord::Migration[8.1]
  def up
    return unless OtaLinks::AuditImport::DEFAULT_PATH.exist?

    if Rails.env.production?
      OtaLinkImportJob.perform_later
    else
      OtaLinkImportJob.perform_now
    end
  end

  def down; end
end
