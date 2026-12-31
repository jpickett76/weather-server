# What the weeks after the 7-day forecast look like, from NOAA's Climate Prediction Center. These aren't daily
# forecasts: for days 6-10 and 8-14 they give the chance of being warmer or colder, and wetter or drier,
# than normal for the time of year. https://www.cpc.ncep.noaa.gov/products/predictions/610day/
class Outlook
  BASE = "https://mapservices.weather.noaa.gov/vector/rest/services/outlooks"
  PERIODS = { "6-10 days" => "cpc_6_10_day_outlk", "8-14 days" => "cpc_8_14_day_outlk" }.freeze
  LAYERS = { temperature: 0, precipitation: 1 }.freeze
  # CPC's category names, and how to say them for each kind of outlook.
  WORDS = {
    temperature: { "Above" => "Warmer than normal", "Below" => "Colder than normal", "Normal" => "Near normal" },
    precipitation: { "Above" => "Wetter than normal", "Below" => "Drier than normal", "Normal" => "Near normal" }
  }.freeze

  def initialize(point) = @point = point

  def as_json(*)
    PERIODS.filter_map do |label, service|
      parts = LAYERS.to_h { |kind, layer| [kind, lookup(service, layer)] }
      dates = parts.values.compact.first
      next unless dates

      { period: label, start: dates[:start], end: dates[:end],
        temperature: describe(:temperature, parts[:temperature]), precipitation: describe(:precipitation, parts[:precipitation]) }
    end.as_json
  end

  private

  # The outlook area this point falls in, or {start:, end:} only when CPC calls it "equal chances" (no area drawn).
  def lookup(service, layer)
    query = { geometry: "#{@point.lon},#{@point.lat}", geometryType: "esriGeometryPoint", inSR: 4326,
              spatialRel: "esriSpatialRelIntersects", outFields: "cat,prob,start_date,end_date", returnGeometry: false, f: "json" }
    body = Upstream.get("#{BASE}/#{service}/MapServer/#{layer}/query?#{query.to_query}", ttl: 3.hours, max_stale: 2.days).body
    raise Upstream::Unavailable, "NOAA's outlook service answered with an error" if body["error"]

    found = Array(body["features"]).first&.dig("attributes") or return
    { category: found["cat"], probability: found["prob"]&.round,
      start: Time.at(found["start_date"] / 1000).utc.to_date.iso8601, end: Time.at(found["end_date"] / 1000).utc.to_date.iso8601 }
  end

  def describe(kind, part)
    return { category: "EC", summary: "Equal chances", probability: nil } unless part&.dig(:category)

    { category: part[:category], summary: WORDS[kind][part[:category]] || part[:category], probability: part[:probability] }
  end
end
