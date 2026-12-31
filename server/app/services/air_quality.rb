# Air quality now and for the next days, from the EPA's AirNow. AirNow publishes one public file, updated hourly,
# with the current readings and forecasts for every reporting area in the country (no key needed); this picks the
# reporting area nearest the place. (AirNow's keyed lat/long web services were retired on 1 October 2026.)
# File layout: https://docs.airnowapi.org/docs/ReportingAreaFactSheet.pdf
class AirQuality
  FILE = "https://files.airnowtech.org/airnow/today/reportingarea.dat"
  REACH_MILES = 75 # for the latest reading
  FORECAST_REACH_MILES = 150 # forecasts are only issued for some (mostly city) areas each day, so look further
  CATEGORIES = [nil, "Good", "Moderate", "Unhealthy for sensitive groups", "Unhealthy", "Very unhealthy", "Hazardous"].freeze
  POLLUTANTS = { "OZONE" => "Ozone", "O3" => "Ozone", "PM2.5" => "Fine particles (smoke, haze)", "PM10" => "Dust",
                 "CO" => "Carbon monoxide", "NO2" => "Nitrogen dioxide", "SO2" => "Sulfur dioxide" }.freeze

  def initialize(point) = @point = point

  # nil when no reporting area is close enough to say anything useful.
  def as_json(*)
    rows = nearest_area(REACH_MILES) { |area| area.any? { _1["type"] == "O" } } or return
    now = rows.select { _1["type"] == "O" }
    upcoming = ->(row) { row["type"] == "F" && row["date"] >= today }
    forecast_rows = nearest_area(FORECAST_REACH_MILES) { |area| area.any?(&upcoming) } || []
    ahead = forecast_rows.select(&upcoming)
    {
      area: name(rows),
      distance_miles: miles(rows),
      forecast_area: (name(forecast_rows) if forecast_rows.any? && name(forecast_rows) != name(rows)),
      forecast_distance_miles: (miles(forecast_rows) if forecast_rows.any?),
      current: worst(now)&.then { summary(_1) },
      pollutants: now.sort_by { -level(_1) }.map { summary(_1) },
      forecast: ahead.group_by { _1["date"] }.filter_map do |date, day|
        top = worst(day) or next
        summary(top).merge(date:, action_day: day.any? { _1["action_day"] }, discussion: day.filter_map { _1["discussion"] }.first)
      end.sort_by { _1[:date] }
    }.as_json
  end

  private

  # The rows of the nearest reporting area, within [reach] miles, that passes the block.
  def nearest_area(reach, &wanted)
    @rows ||= Upstream.get(FILE, ttl: 30.minutes, max_stale: 6.hours, headers: { "Accept" => "*/*" }, parse: ->(text) { parse(text) }).body
    @areas ||= @rows.group_by { [_1["area"], _1["state"]] }.values.sort_by { miles(_1) }
    @areas.take_while { miles(_1) <= reach }.find(&wanted)
  end

  # "Today" as the file sees it: the date most of its latest readings are for. (A forecast's day number counts from
  # the day it was issued, not from today, so it can't be used for this.)
  def today
    @today ||= @rows.select { _1["type"] == "O" }.map { _1["date"] }.tally.max_by(&:last)&.first || Date.current.iso8601
  end

  def name(rows) = "#{rows.first['area']}, #{rows.first['state']}"
  def miles(rows) = @point.miles_to(Point.new(rows.first["lat"], rows.first["lon"])).round

  # IssueDate|ValidDate|ValidTime|TimeZone|DayIndex|DataType|Primary|ReportingArea|State|Lat|Lon|Parameter|AQI|
  # Category|ActionDay|Discussion|Agency. DataType: Y = yesterday's reading, O = latest reading, F = forecast.
  def parse(text)
    text.each_line.filter_map do |line|
      f = line.chomp.split("|", -1)
      next unless f.size >= 16 && %w[O F].include?(f[5])

      month, day, year = f[1].split("/").map(&:to_i)
      next unless year && month && day

      { "type" => f[5], "date" => format("20%02d-%02d-%02d", year, month, day), "area" => f[7], "state" => f[8],
        "lat" => f[9].to_f, "lon" => f[10].to_f, "parameter" => f[11], "aqi" => f[12].presence&.to_i,
        "category" => f[13], "action_day" => f[14].casecmp?("yes"), "discussion" => f[15].presence }
    end
  end

  def level(row) = CATEGORIES.index { _1&.casecmp?(row["category"].to_s) } || 0

  # The pollutant in the worst category decides; among equals, the higher number.
  def worst(rows) = rows.select { level(_1).positive? }.max_by { [level(_1), _1["aqi"].to_i] }

  def summary(row)
    { aqi: row["aqi"], level: level(row), category: CATEGORIES[level(row)] || row["category"],
      pollutant: POLLUTANTS[row["parameter"]] || row["parameter"] }
  end
end
