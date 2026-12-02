require "uri"

donation_url = ENV["DONATION_URL"].presence || Rails.application.credentials.dig(:donations, :url).presence
uri = begin
  URI.parse(donation_url.to_s)
rescue URI::InvalidURIError
  nil
end
Rails.configuration.x.donation_url = (uri.to_s if uri.is_a?(URI::HTTPS) && uri.host.present?)
