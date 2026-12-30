# Nearest USGS stream gauges, from the current Water Data API (the older waterservices.usgs.gov is being retired).
# https://api.waterdata.usgs.gov/docs/ogcapi
class RiverGauges
  BASE = "https://api.waterdata.usgs.gov/ogcapi/v1/collections"
  GAUGE_HEIGHT = "00065"

  def initialize(point, limit: 6, reach: 0.35)
    @point, @limit, @reach = point, limit, reach # reach is in degrees, roughly 25 miles
  end

  def as_json(*)
    nearest.map do |distance, position, reading|
      id = reading["monitoring_location_id"]
      { id:, name: name_of(id), distance_miles: distance, lat: position.lat, lon: position.lon,
        gauge_height_ft: reading["value"].to_f, observed_at: reading["time"], provisional: reading["approval_status"] != "Approved",
        url: "https://waterdata.usgs.gov/monitoring-location/#{id}/" }
    end.as_json
  end

  private

  def nearest
    query = { f: "json", parameter_code: GAUGE_HEIGHT, bbox: bbox.join(","), limit: 500 }.to_query
    features = Upstream.get("#{BASE}/latest-continuous/items?#{query}", ttl: 15.minutes, headers:).body["features"]
    features.filter_map do |f|
      lon, lat = f.dig("geometry", "coordinates")
      reading = f["properties"]
      next if lat.nil? || reading["value"].blank? || Time.iso8601(reading["time"]) < 1.day.ago

      position = Point.new(lat, lon)
      [@point.miles_to(position), position, reading]
    end.sort_by(&:first).uniq { |_, _, reading| reading["monitoring_location_id"] }.first(@limit)
  end

  # Rounded so people in the same town share one lookup.
  def bbox
    lat, lon = @point.lat.round(1), @point.lon.round(1)
    [lon - @reach, lat - @reach, lon + @reach, lat + @reach].map { _1.round(2) }
  end

  def name_of(id)
    Upstream.get("#{BASE}/monitoring-locations/items/#{id}?f=json", ttl: 30.days, max_stale: 1.year, headers:)
            .body.dig("properties", "monitoring_location_name")&.titleize || id
  rescue Upstream::Error
    id
  end

  def headers = ENV["USGS_API_KEY"].present? ? { "X-Api-Key" => ENV["USGS_API_KEY"] } : {}
end
