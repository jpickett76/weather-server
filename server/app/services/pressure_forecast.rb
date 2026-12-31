# Hourly sea-level pressure for the next 16 days. The National Weather Service doesn't forecast pressure for a
# point, so this asks Open-Meteo for NOAA's own GFS model run at this location. Open-Meteo is free for
# non-commercial use without a key, and asks for credit: https://open-meteo.com/en/terms
class PressureForecast
  URL = "https://api.open-meteo.com/v1/gfs"
  CREDIT = "Pressure forecast: NOAA GFS model via Open-Meteo.com"

  def initialize(point) = @point = point

  # [{time:, inhg:}, ...] hourly, oldest first, from the current hour on.
  def hours
    @hours ||= begin
      query = { latitude: @point.lat, longitude: @point.lon, hourly: "pressure_msl", forecast_days: 16, timezone: "UTC" }
      hourly = Upstream.get("#{URL}?#{query.to_query}", ttl: 1.hour, max_stale: 12.hours).body.fetch("hourly")
      this_hour = Time.current.utc.beginning_of_hour
      hourly.fetch("time").zip(hourly.fetch("pressure_msl")).filter_map do |time, hpa|
        at = Time.iso8601("#{time}:00Z")
        { time: at.iso8601, inhg: Units.inches_of_mercury(hpa * 100) } if hpa && at >= this_hour
      end
    end
  end

  # Pressure for the hour that starts at [time], for adding to the NWS hourly forecast.
  def at(time)
    @by_hour ||= hours.to_h { [_1[:time], _1[:inhg]] }
    at = time.is_a?(String) ? Time.iso8601(time) : time
    @by_hour[at.utc.beginning_of_hour.iso8601]
  rescue ArgumentError
    nil
  end

  def as_json(*) = { credit: CREDIT, hours: }.as_json
end
