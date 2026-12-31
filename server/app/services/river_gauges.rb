# Nearby river gauges from NOAA's National Water Prediction Service: the level now, whether it's flooding, the
# official river forecast where there is one, and the levels at which that river floods.
# https://api.water.noaa.gov/nwps/v1/docs/
class RiverGauges
  BASE = "https://api.water.noaa.gov/nwps/v1/gauges"
  STAGES = %w[action minor moderate major].freeze
  # What NWPS's flood categories mean to a person.
  CATEGORIES = { "no_flooding" => "Normal", "action" => "Near flood stage", "minor" => "Minor flooding",
                 "moderate" => "Moderate flooding", "major" => "Major flooding" }.freeze

  def initialize(point, limit: 6, reach: 0.45)
    @point, @limit, @reach = point, limit, reach # reach is in degrees, roughly 30 miles
  end

  def as_json(*)
    nearest.map { |distance, g| describe(g, distance) }.as_json
  end

  private

  def nearest
    lat, lon = @point.lat.round(1), @point.lon.round(1) # rounded so people in the same town share one lookup
    query = { "bbox.xmin" => lon - @reach, "bbox.ymin" => lat - @reach, "bbox.xmax" => lon + @reach, "bbox.ymax" => lat + @reach,
              "srid" => "EPSG_4326" }.transform_values { _1.is_a?(Float) ? _1.round(2) : _1 }
    gauges = Upstream.get("#{BASE}?#{query.to_query}", ttl: 15.minutes).body.fetch("gauges", [])
    gauges.filter_map do |g|
      next unless reading(g.dig("status", "observed")) && g["latitude"] && g["longitude"]

      [@point.miles_to(Point.new(g["latitude"], g["longitude"])), g]
    end.sort_by(&:first).first(@limit)
  end

  def describe(g, distance)
    now = reading(g.dig("status", "observed"))
    ahead = reading(g.dig("status", "forecast"))
    { id: g["lid"], name: g["name"], distance_miles: distance, lat: g["latitude"], lon: g["longitude"],
      stage_ft: now[:stage], observed_at: now[:at], status: now[:category], status_name: CATEGORIES[now[:category]],
      forecast: ahead && { stage_ft: ahead[:stage], at: ahead[:at], status: ahead[:category], status_name: CATEGORIES[ahead[:category]] },
      flood_stages_ft: flood_stages(g["lid"]), url: "https://water.noaa.gov/gauges/#{g['lid']&.downcase}" }
  end

  # -999 and "not current" are NWPS's ways of saying there's no reading.
  def reading(r)
    return unless r && r["primary"].to_f > -999 && r["primaryUnit"] == "ft" && !r["floodCategory"].to_s.end_with?("not_current")

    { stage: r["primary"].to_f.round(2), at: r["validTime"], category: r["floodCategory"] }
  end

  # Flood stages rarely change, so each gauge's details are kept for a week.
  def flood_stages(lid)
    categories = Upstream.get("#{BASE}/#{lid}", ttl: 7.days, max_stale: 60.days).body.dig("flood", "categories") || {}
    STAGES.to_h { [_1, categories.dig(_1, "stage")] }.select { |_, ft| ft.is_a?(Numeric) && ft.positive? }
  rescue Upstream::Error
    {}
  end
end
