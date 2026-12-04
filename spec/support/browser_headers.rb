# Headers of a click on one of our pages in a real browser, which
# PageView.automated? and OutboundController#count_click? look for.
module BrowserHeaders
  def browser_headers(referer = "http://www.example.com/destinations/hvar")
    { "User-Agent" => "Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0",
      "Accept-Language" => "en-GB,en;q=0.9", "Sec-Fetch-Mode" => "navigate", "Referer" => referer }
  end
end

RSpec.configure { |config| config.include BrowserHeaders, type: :request }
