# Air quality now and the next couple of days, from the EPA's AirNow. Optional: it needs a free key from
# https://docs.airnowapi.org/account/request/ in AIRNOW_API_KEY. Without one, the weather report leaves it out.
class AirQuality
  BASE = "https://www.airnowapi.org/aq"
  REACH_MILES = 50
  CATEGORIES = [nil, "Good", "Moderate", "Unhealthy for sensitive groups", "Unhealthy", "Very unhealthy", "Hazardous"].freeze
  POLLUTANTS = { "O3" => "Ozone", "PM2.5" => "Fine particles (smoke, haze)", "PM10" => "Dust", "CO" => "Carbon monoxide",
                 "NO2" => "Nitrogen dioxide", "SO2" => "Sulfur dioxide" }.freeze

  def self.configured? = ENV["AIRNOW_API_KEY"].present?

  def initialize(point) = @point = point

  def as_json(*)
    now = readings("observation/latLong/current", ttl: 30.minutes)
    ahead = readings("forecast/latLong", ttl: 1.hour)
    {
      area: [now.first&.dig("ReportingArea"), now.first&.dig("StateCode")].compact.join(", ").presence,
      current: worst(now)&.then { summary(_1) },
      pollutants: now.sort_by { -_1["AQI"].to_i }.map { summary(_1) },
      forecast: ahead.group_by { _1["DateForecast"].to_s.strip }.filter_map do |date, rows|
        top = worst(rows) or next
        summary(top).merge(date:, action_day: rows.any? { _1["ActionDay"] }, discussion: rows.filter_map { _1["Discussion"].presence }.first)
      end.sort_by { _1[:date] }
    }.as_json
  end

  private

  def readings(path, ttl:)
    query = { format: "application/json", latitude: @point.lat, longitude: @point.lon, distance: REACH_MILES,
              API_KEY: ENV.fetch("AIRNOW_API_KEY") }
    Array(Upstream.get("#{BASE}/#{path}/?#{query.to_query}", ttl:, max_stale: 6.hours).body)
  end

  # The pollutant with the highest index decides the day. -1 means AirNow has a category but no number.
  def worst(rows) = rows.select { _1.dig("Category", "Number").to_i.positive? }.max_by { [_1.dig("Category", "Number").to_i, _1["AQI"].to_i] }

  def summary(row)
    number = row.dig("Category", "Number").to_i
    { aqi: row["AQI"].to_i.positive? ? row["AQI"].to_i : nil, level: number, category: CATEGORIES[number] || row.dig("Category", "Name"),
      pollutant: POLLUTANTS[row["ParameterName"]] || row["ParameterName"] }
  end
end
