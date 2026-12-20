# Daily: submits the pages that changed since the last successful run to
# IndexNow (all sitemap pages on the first run). See Indexnow.
class IndexnowJob < ApplicationJob
  queue_as :default

  LAST_RUN_KEY = "indexnow:last_submitted_at".freeze

  def perform(now: Time.current)
    return unless Indexnow.enabled?

    since = Rails.cache.read(LAST_RUN_KEY)
    urls = IndexnowUrls.new(since:).urls
    Indexnow.submit(urls) if urls.any?
    Rails.cache.write(LAST_RUN_KEY, now)
    Rails.logger.info("IndexNow: submitted #{urls.size} URLs#{" changed since #{since.utc.iso8601}" if since}")
  end
end
