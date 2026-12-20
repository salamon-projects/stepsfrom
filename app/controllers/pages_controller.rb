class PagesController < ApplicationController
  def how_we_verify
    @config = Waterfront.config
  end

  def affiliate_disclosure; end

  def privacy; end

  # A plain-text summary of the site for AI assistants and agents
  # (https://llmstxt.org): what is measured, how, and links to every
  # destination and guide with their current figures.
  def llms
    @destinations = Destination.published.ordered.to_a
    @countries = Country.published
    @guides = Guide.published
    @config = Waterfront.config
    render formats: :text, content_type: "text/plain"
  end

  def indexnow_key
    render plain: Indexnow.key
  end

  def robots
    render plain: <<~TXT
      User-agent: *
      Disallow: /go/
      Disallow: /admin
      Disallow: /search

      Sitemap: #{sitemap_url}
    TXT
  end
end
