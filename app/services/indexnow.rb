require "net/http"

# IndexNow (https://www.indexnow.org): tells Bing and the other IndexNow
# search engines which of our pages changed, so they recrawl them within days
# instead of weeks. Bing's index also feeds ChatGPT search and Copilot.
#
# The key is derived from secret_key_base, so there is nothing to configure;
# /indexnow-key.txt serves it. Only production submits (INDEXNOW=0 turns it
# off); IndexnowJob runs daily from config/recurring.yml.
module Indexnow
  ENDPOINT = URI("https://api.indexnow.org/indexnow")
  BATCH = 10_000

  class Error < StandardError; end

  def self.key
    OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, "indexnow")[0, 32]
  end

  def self.enabled?
    Rails.env.production? && ENV["INDEXNOW"] != "0"
  end

  def self.host
    ENV.fetch("APP_HOST", "stepsfrom.com")
  end

  # Submits the URLs in batches; raises Indexnow::Error unless every batch
  # was accepted (200 or 202).
  def self.submit(urls)
    urls.uniq.each_slice(BATCH) do |batch|
      body = { host:, key:, keyLocation: "https://#{host}/indexnow-key.txt", urlList: batch }.to_json
      response = Net::HTTP.start(ENDPOINT.host, ENDPOINT.port, use_ssl: true, open_timeout: 15, read_timeout: 60) do |http|
        http.post(ENDPOINT.path, body, "Content-Type" => "application/json; charset=utf-8")
      end
      next if %w[200 202].include?(response.code)

      raise Error, "IndexNow answered HTTP #{response.code} for #{batch.size} URLs: #{response.body.to_s[0, 200]}"
    end
  end
end
