# Everything the main screen needs for one location, in US units. Each section is fetched
# separately: if one service is down, that section is null and the rest still shows.
class WeatherReport
  attr_reader :errors

  def initialize(point)
    @point = point
    @errors = {}
    @stale = false
  end

  def as_json(*)
    alerts = section(:alerts) { Nws.parse_alerts(use(Nws.alerts(@point))).sort_by { -_1.rank } }
    location = Nws.location(@point)
    {
      place: place(location),
      alerts:, # null means "couldn't check", which is not the same as "no alerts"
      current: section(:current) { current(location) },
      hourly: section(:hourly) { hourly(location) },
      daily: section(:daily) { daily(location) },
      amounts: section(:amounts) { amounts(location) },
      pressure: section(:pressure) { (pressure_series or raise Upstream::Unavailable, "The pressure forecast didn't load").as_json },
      outlook: section(:outlook) { Outlook.new(@point).as_json }, # days 6-14: warmer/colder, wetter/drier than normal
      storm_outlook: section(:storm_outlook) { StormOutlook.new(@point).as_json }, # SPC severe storm risk, days 1-3
      tropical: section(:tropical) { Tropical.new(@point).as_json }, # active hurricanes and tropical storms
      air_quality: (section(:air_quality) { AirQuality.new(@point).as_json } if AirQuality.configured?), # null when off
      stale: @stale,
      errors:,
      generated_at: Time.current.iso8601
    }.as_json
  end

  private

  def section(name)
    yield
  rescue Upstream::Error => e
    @errors[name] = e.message
    nil
  end

  def use(result)
    @stale ||= result.stale
    result.body
  end

  def place(location)
    nearby = location.dig("relativeLocation", "properties") || {}
    { city: nearby["city"], state: nearby["state"], time_zone: location["timeZone"], radar_station: location["radarStation"],
      office: location["gridId"], lat: @point.lat, lon: @point.lon }
  end

  def current(location)
    stations = use(Upstream.get(location["observationStations"], ttl: 1.day, max_stale: 30.days))["features"]
    # The nearest station is sometimes offline, so try a few and skip old readings.
    stations.first(3).each do |station|
      id = station.dig("properties", "stationIdentifier")
      reading = use(Upstream.get("#{Nws::BASE}/stations/#{id}/observations/latest", ttl: 5.minutes))["properties"]
      next if reading.dig("temperature", "value").nil? || Time.iso8601(reading["timestamp"]) < 2.hours.ago

      return observation(reading, id, station.dig("properties", "name")).merge(pressure_trend(id, reading))
    rescue Upstream::Error
      next
    end
    raise Upstream::Unavailable, "No nearby weather station has a recent reading"
  end

  def observation(o, id, name)
    value = ->(key) { o.dig(key, "value") }
    temperature = Units.fahrenheit(value["temperature"])
    {
      station: id, station_name: name, observed_at: o["timestamp"], conditions: o["textDescription"], temperature:,
      feels_like: Units.fahrenheit(value["heatIndex"] || value["windChill"]) || temperature,
      dew_point: Units.fahrenheit(value["dewpoint"]), humidity: value["relativeHumidity"]&.round,
      wind_mph: Units.mph(value["windSpeed"]), gust_mph: Units.mph(value["windGust"]),
      wind_direction: value["windDirection"], pressure_inhg: Units.inches_of_mercury(value["barometricPressure"]),
      visibility_miles: Units.miles(value["visibility"])
    }
  end

  # Rising, falling or steady over the last 3 hours, the way a barometer is read. NWS doesn't forecast pressure for
  # a point, so this is the best local guide; the highs and lows on the map show where it's heading.
  def pressure_trend(station, latest)
    now = latest.dig("barometricPressure", "value")
    return {} unless now

    history = Upstream.get("#{Nws::BASE}/stations/#{station}/observations?limit=12", ttl: 10.minutes).body["features"] || []
    target = Time.iso8601(latest["timestamp"]) - 3.hours
    earlier = history.map { _1["properties"] }.select { _1.dig("barometricPressure", "value") }
                     .min_by { (Time.iso8601(_1["timestamp"]) - target).abs }
    return {} unless earlier && (Time.iso8601(earlier["timestamp"]) - target).abs <= 45.minutes

    change = now - earlier.dig("barometricPressure", "value") # pascals; 100 Pa (1 hPa) in 3 hours is a real change
    { pressure_trend: change > 100 ? "rising" : change < -100 ? "falling" : "steady",
      pressure_change_inhg: Units.inches_of_mercury(change) }
  rescue Upstream::Error, ArgumentError, TypeError
    {}
  end

  def hourly(location)
    periods = use(Upstream.get(location["forecastHourly"], ttl: 15.minutes)).dig("properties", "periods")
    grid = begin
      grid_data(location)
    rescue Upstream::Error
      {} # feels-like and gusts are extras; the hourly forecast is still useful without them
    end
    feels = GridSeries.new(grid["apparentTemperature"])
    gusts = GridSeries.new(grid["windGust"])
    pressure = pressure_series # nil if Open-Meteo didn't answer; the hourly forecast still works without it

    periods.reject { |p| Time.iso8601(p["endTime"]).past? }.map do |p|
      at = Time.iso8601(p["startTime"])
      { time: p["startTime"], temperature: p["temperature"], feels_like: Units.fahrenheit(feels.at(at)),
        precip_chance: p.dig("probabilityOfPrecipitation", "value") || 0, humidity: p.dig("relativeHumidity", "value"),
        wind: p["windSpeed"], wind_direction: p["windDirection"], gust_mph: Units.mph(gusts.at(at)),
        conditions: p["shortForecast"], daytime: p["isDaytime"], pressure_inhg: pressure&.at(at) }
    end
  end

  def pressure_series
    @pressure ||= PressureForecast.new(@point).tap(&:hours)
  rescue Upstream::Error, KeyError
    nil
  end

  def daily(location)
    use(Upstream.get(location["forecast"], ttl: 15.minutes)).dig("properties", "periods").map do |p|
      { name: p["name"], start: p["startTime"], end: p["endTime"], daytime: p["isDaytime"], temperature: p["temperature"],
        precip_chance: p.dig("probabilityOfPrecipitation", "value") || 0, wind: p["windSpeed"],
        wind_direction: p["windDirection"], conditions: p["shortForecast"], details: p["detailedForecast"] }
    end
  end

  # Expected rain and snow totals, in inches, for each block of hours NWS forecasts.
  def amounts(location)
    grid = grid_data(location)
    { rain: grid["quantitativePrecipitation"], snow: grid["snowfallAmount"] }.transform_values do |series|
      GridSeries.new(series).upcoming.map do |range, mm|
        { start: range.begin.iso8601, end: range.end.iso8601, inches: Units.inches(mm) }
      end
    end
  end

  def grid_data(location) = use(Upstream.get(location["forecastGridData"], ttl: 30.minutes))["properties"]
end
