# National Weather Service, https://www.weather.gov/documentation/services-web-api
module Nws
  BASE = "https://api.weather.gov"

  module_function

  def location(point) = Upstream.get("#{BASE}/points/#{point}", ttl: 1.day, max_stale: 30.days).body["properties"]

  def alerts_url(point) = "#{BASE}/alerts/active?point=#{point}"

  def alerts(point) = Upstream.get(alerts_url(point), ttl: 1.minute, max_stale: 10.minutes)

  def parse_alerts(body) = body.fetch("features").map { |f| Alert.new(f["properties"], f["geometry"]) }.select(&:live?)
end
