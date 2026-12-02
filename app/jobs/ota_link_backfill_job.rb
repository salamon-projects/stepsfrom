# Looks up unreviewed booking-site links (OtaLinks::Backfill), one site or all.
# Nothing to do until a site has a resolver.
class OtaLinkBackfillJob < ApplicationJob
  queue_as :default

  def perform(ota = nil)
    (ota ? [ ota.to_s ] : Listing::OTAS).index_with { |site| OtaLinks::Backfill.new(site, pause: 1).call }
  end
end
