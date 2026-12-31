# The Storm Prediction Center's severe thunderstorm risk for a place, today and the next two days: the same
# "Marginal / Slight / Enhanced / Moderate / High risk" categories TV forecasters show.
# https://www.spc.noaa.gov/misc/about.html#Categorical
class StormOutlook
  SERVICE = "https://mapservices.weather.noaa.gov/vector/rest/services/outlooks/SPC_wx_outlks/MapServer"
  CATEGORICAL_LAYERS = { 1 => 1, 2 => 9, 3 => 17 }.freeze # day => layer
  # SPC's codes, from least to most dangerous. "TSTM" means thunderstorms but nothing severe expected.
  LEVELS = %w[NONE TSTM MRGL SLGT ENH MDT HIGH].freeze
  NAMES = { "NONE" => "No thunderstorms expected", "TSTM" => "Thunderstorms possible, not severe", "MRGL" => "Marginal risk",
            "SLGT" => "Slight risk", "ENH" => "Enhanced risk", "MDT" => "Moderate risk", "HIGH" => "High risk" }.freeze
  MEANINGS = {
    "MRGL" => "Isolated severe storms possible", "SLGT" => "Scattered severe storms possible",
    "ENH" => "Numerous severe storms possible", "MDT" => "Widespread severe storms likely",
    "HIGH" => "Widespread, long-lived or intense severe storms expected"
  }.freeze

  def initialize(point) = @point = point

  def as_json(*)
    CATEGORICAL_LAYERS.map { |day, layer| for_day(day, layer) }.as_json
  end

  private

  def for_day(day, layer)
    query = { geometry: "#{@point.lon},#{@point.lat}", geometryType: "esriGeometryPoint", inSR: 4326,
              spatialRel: "esriSpatialRelIntersects", outFields: "label,valid,expire", returnGeometry: false, f: "json" }
    body = Upstream.get("#{SERVICE}/#{layer}/query?#{query.to_query}", ttl: 15.minutes, max_stale: 6.hours).body
    raise Upstream::Unavailable, "NOAA's storm outlook service answered with an error" if body["error"]

    # Risk areas nest inside each other, so a place can be in several. The most serious one counts.
    areas = Array(body["features"]).map { _1["attributes"] }
    top = areas.max_by { LEVELS.index(_1["label"]) || 0 }
    code = LEVELS.include?(top&.dig("label")) ? top["label"] : "NONE"
    { day:, code:, level: LEVELS.index(code), name: NAMES[code], meaning: MEANINGS[code],
      valid: spc_time(top&.dig("valid")), expires: spc_time(top&.dig("expire")) }
  end

  # SPC writes times as 202612302000 (UTC).
  def spc_time(value)
    value.to_s.match?(/\A\d{12}\z/) ? Time.strptime("#{value}Z", "%Y%m%d%H%M%z").utc.iso8601 : nil
  end
end
