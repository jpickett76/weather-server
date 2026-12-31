# Active hurricanes and tropical storms from the National Hurricane Center, nearest first.
# https://www.nhc.noaa.gov/productexamples/NHC_JSON_Sample.json
class Tropical
  CURRENT = "https://www.nhc.noaa.gov/CurrentStorms.json"
  KINDS = { "HU" => "Hurricane", "TS" => "Tropical storm", "TD" => "Tropical depression", "STS" => "Subtropical storm",
            "SD" => "Subtropical depression", "PTC" => "Potential tropical cyclone", "PC" => "Post-tropical cyclone",
            "TY" => "Typhoon", "STY" => "Super typhoon" }.freeze

  def initialize(point) = @point = point

  def as_json(*)
    storms = Upstream.get(CURRENT, ttl: 10.minutes, max_stale: 3.hours).body.fetch("activeStorms", [])
    storms.filter_map { describe(_1) }.sort_by { _1[:distance_miles] }.as_json
  end

  private

  def describe(s)
    lat, lon = s["latitudeNumeric"], s["longitudeNumeric"]
    return unless lat.is_a?(Numeric) && lon.is_a?(Numeric)

    knots = s["intensity"].to_i
    { id: s["id"], name: s["name"], kind: KINDS[s["classification"]] || s["classification"],
      category: knots >= 64 ? hurricane_category(knots) : nil, wind_mph: (knots * 1.15078).round,
      pressure_mb: s["pressure"].to_i.nonzero?, moving: [s["movementDir"]&.then { compass(_1) }, s["movementSpeed"]&.then { "#{(_1.to_i * 1.15078).round} mph" }].compact.join(" at ").presence,
      lat:, lon:, distance_miles: @point.miles_to(Point.new(lat, lon)).round, updated_at: s["lastUpdate"],
      advisory_url: s.dig("publicAdvisory", "url"), graphics_url: s.dig("forecastGraphics", "url") }
  end

  def hurricane_category(knots) = [[64, 1], [83, 2], [96, 3], [113, 4], [137, 5]].select { knots >= _1[0] }.last[1]

  def compass(degrees) = %w[N NE E SE S SW W NW][((degrees.to_i % 360) / 45.0).round % 8]
end
