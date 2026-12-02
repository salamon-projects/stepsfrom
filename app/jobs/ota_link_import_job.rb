# Loads the booking-site link audit (OtaLinks::AuditImport). Enqueued by the
# deploy's migration so the server does not wait for it; safe to run again.
class OtaLinkImportJob < ApplicationJob
  queue_as :default

  def perform(path = OtaLinks::AuditImport::DEFAULT_PATH.to_s)
    import = OtaLinks::AuditImport.new(path)
    import.call
    Rails.logger.info("OTA link audit import:\n#{import.summary}")
    import.counts
  end
end
