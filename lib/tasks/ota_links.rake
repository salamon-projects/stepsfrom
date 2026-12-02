namespace :ota_links do
  desc "Load the booking-site link audit CSV into the listings (default db/data/ota_link_audit.csv); safe to re-run"
  task :import, [ :path ] => :environment do |_, args|
    import = OtaLinks::AuditImport.new(args[:path].presence || OtaLinks::AuditImport::DEFAULT_PATH)
    import.call
    puts import.summary
  end

  desc "Look up unreviewed booking-site links (one site, or all); needs a resolver for the site"
  task :backfill, [ :ota ] => :environment do |_, args|
    sites = args[:ota].present? ? [ args[:ota] ] : Listing::OTAS
    abort "Unknown site #{args[:ota]} (one of #{Listing::OTAS.join(', ')})" unless (sites - Listing::OTAS).empty?

    OtaLinkBackfillJob.perform_now(args[:ota].presence).each do |site, counts|
      if counts.nil?
        # TODO: resolvers for Agoda, Booking.com and Expedia (see README).
        puts "#{site}: no resolver yet; unreviewed listings keep their search link"
      else
        puts "#{site}: #{counts.map { |outcome, count| "#{count} #{outcome}" }.join(', ').presence || 'nothing due'}"
      end
    end
  end

  desc "Per-site counts of matched/missing/uncertain/unreviewed links; exits 1 while any listing is unreviewed"
  task status: :environment do
    status = OtaLinks::Status.new
    puts status.report
    exit 1 unless status.done?
  end
end
