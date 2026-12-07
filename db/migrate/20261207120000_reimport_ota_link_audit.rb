# Loads the updated booking-site link audit (db/data/ota_link_audit.csv of
# 2026-12-07) once on deploy, like 20261202130000_import_ota_link_audit. The
# import upgrades earlier automatic rows, never touches what an admin set or
# entered, and gives the same rows when run again. In production it runs as a
# job so the new version is not held back while thousands of rows are written.
class ReimportOtaLinkAudit < ActiveRecord::Migration[8.1]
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
