ENV["RAILS_ENV"] = "test"
require_relative "../config/environment"
require "rails/test_help"

# Stands in for the internet. Unlisted addresses fail like a dead service.
class FakeWeb
  attr_reader :calls

  def initialize = (@routes, @calls = [], [])

  def on(pattern, body = nil, status: 200, location: nil, &block)
    @routes.unshift([pattern, block || -> { Upstream::Response.new(status:, body: body.is_a?(String) ? body : body.to_json, location:) }])
    self
  end

  def down(pattern) = on(pattern) { raise SocketError, "down" }

  def call(url, _headers)
    @calls << url
    route = @routes.find { |pattern, _| pattern === url } or raise SocketError, "no route for #{url}"
    route.last.call
  end
end

module WeatherFixtures
  LAT, LON = 40.713, -74.006
  API = "https://api.weather.gov"

  def fake_web
    @fake_web ||= FakeWeb.new.tap do |web|
      web.on(%r{/points/}, { properties: {
        gridId: "OKX", timeZone: "America/New_York", radarStation: "KDIX",
        relativeLocation: { properties: { city: "New York", state: "NY" } },
        forecast: "#{API}/gridpoints/OKX/33,35/forecast", forecastHourly: "#{API}/gridpoints/OKX/33,35/forecast/hourly",
        forecastGridData: "#{API}/gridpoints/OKX/33,35", observationStations: "#{API}/gridpoints/OKX/33,35/stations"
      } })
      web.on(%r{/33,35$}, { properties: {
        apparentTemperature: { values: [{ validTime: "#{hour.iso8601}/PT3H", value: -5 }] },
        windGust: { values: [{ validTime: "#{hour.iso8601}/P1DT6H", value: 40.0 }] },
        quantitativePrecipitation: { values: [{ validTime: "#{(hour - 1.day).iso8601}/PT6H", value: 99 }, { validTime: "#{hour.iso8601}/PT6H", value: 12.7 }] },
        snowfallAmount: { values: [{ validTime: "#{hour.iso8601}/PT6H", value: 50.8 }] }
      } })
      web.on(/forecast$/, { properties: { periods: [period("Tonight", hour, 12.hours)] } })
      web.on(/hourly$/, { properties: { periods: [period("", hour, 1.hour), period("", hour + 4.hours, 1.hour)] } })
      web.on(/stations$/, { features: %w[KDEAD KNYC].map { |id| { properties: { stationIdentifier: id, name: "#{id} station" } } } })
      web.on(/KDEAD/, { properties: { timestamp: 5.minutes.ago.iso8601, temperature: { value: nil } } })
      web.on(/KNYC/, { properties: { timestamp: 20.minutes.ago.iso8601, textDescription: "Cloudy", temperature: { value: 0 },
                                     windChill: { value: -4.0 }, windSpeed: { value: 16.09344 }, windGust: { value: nil },
                                     barometricPressure: { value: 101_325 }, visibility: { value: 16_093.44 }, relativeHumidity: { value: 55.4 } } })
      web.on(%r{/alerts/active}, alerts_body)
      web.on(%r{outlooks/cpc_6_10.*/MapServer/0/}, outlook_area("Above", 70, 6, 10))
      web.on(%r{outlooks/cpc_6_10.*/MapServer/1/}, outlook_area("Below", 40, 6, 10))
      web.on(%r{outlooks/cpc_8_14.*/MapServer/0/}, { features: [] }) # "equal chances": no area covers the point
      web.on(%r{outlooks/cpc_8_14.*/MapServer/1/}, outlook_area("Above", 33, 8, 14))
      # Storm Prediction Center: risk areas nest, so a point is often in more than one.
      web.on(%r{SPC_wx_outlks/MapServer/\d+/query}, { features: [
        { attributes: { label: "TSTM", valid: "202612302000", expire: "202612311200" } },
        { attributes: { label: "SLGT", valid: "202612302000", expire: "202612311200" } }
      ] })
      web.on(/CurrentStorms\.json/, { activeStorms: [] })
      web.on(%r{api\.open-meteo\.com/v1/gfs}, open_meteo_pressure)
      web.on(%r{files\.airnowtech\.org/airnow/today/reportingarea\.dat}, airnow_file)
      # WMS layer lists, numbered in reverse like NOAA's real ones, so code that trusts numbers fails.
      web.on(%r{watch_warn_adv/MapServer/WMSServer\?request=GetCapabilities}, capabilities("0" => "WatchesWarnings", "1" => "CurrentWarnings"))
      web.on(%r{natl_fcst_wx_chart/MapServer/WMSServer\?request=GetCapabilities}, capabilities(
        "10" => "Day 3 Fronts", "11" => "Day 3 Highs and Lows", "22" => "Day 2 Fronts", "23" => "Day 2 Highs and Lows",
        "33" => "Day 1 Rain", "34" => "Day 1 Fronts", "35" => "Day 1 Highs and Lows"
      ))
      web.on(%r{SPC_wx_outlks/MapServer/WMSServer\?request=GetCapabilities}, capabilities("1" => "Day 3 Probabilistic Outlook", "25" => "Day 1 Categorical Outlook"))
      web.on(%r{NHC_tropical_weather/MapServer/WMSServer\?request=GetCapabilities}, capabilities(
        "26" => "CP5 Watch-Warning", "27" => "CP5 Forecast Cone", "28" => "CP5 Forecast Track", "29" => "CP5 Forecast Points",
        "30" => "CP5 Past Points", "270" => "Two-Day: Current Location"
      ))
    end
  end

  def hour = Time.current.beginning_of_hour

  # 48 hours of sea-level pressure from 2 hours ago, falling 1 hPa an hour from 1020, with one gap like the real thing.
  def open_meteo_pressure
    start = Time.current.utc.beginning_of_hour - 2.hours
    times = (0...48).map { (start + _1.hours).strftime("%Y-%m-%dT%H:%M") }
    values = (0...48).map { |i| i == 30 ? nil : 1020.0 - i }
    { hourly_units: { pressure_msl: "hPa" }, hourly: { time: times, pressure_msl: values } }
  end

  # AirNow's public file: one reporting area near the test location, one far away. Dates are relative to today.
  def airnow_file
    d = ->(days) { (Date.current + days).strftime("%m/%d/%y") }
    row = ->(valid, index, type, area, lat, lon, param, aqi, category, action = "No", discussion = "") do
      [d[type == "F" ? -1 : 0], d[valid], "", "EST", type == "F" ? index + 1 : index, type, "Y", area, area == "New York City" ? "NY" : "CA", lat, lon, param, aqi, category, action, discussion, "Agency"].join("|")
    end
    [
      row[-1, -1, "Y", "New York City", 40.7, -74.0, "PM2.5", 80, "Moderate"], # yesterday: ignored
      row[0, 0, "O", "New York City", 40.7, -74.0, "OZONE", 35, "Good"],
      row[0, 0, "O", "New York City", 40.7, -74.0, "PM2.5", 62, "Moderate"],
      row[0, 0, "F", "New York City", 40.7, -74.0, "OZONE", 40, "Good"],
      row[0, 0, "F", "New York City", 40.7, -74.0, "PM2.5", "", "Unhealthy for Sensitive Groups", "Yes", "Smoke from fires."],
      row[1, 1, "F", "New York City", 40.7, -74.0, "OZONE", 30, "Good"],
      row[-1, -1, "F", "New York City", 40.7, -74.0, "OZONE", 50, "Good"], # yesterday's forecast: ignored
      row[0, 0, "O", "Los Angeles", 34.05, -118.24, "PM2.5", 155, "Unhealthy"]
    ].join("\n") + "\n"
  end

  def capabilities(layers)
    items = layers.map { |name, title| "<Layer queryable=\"1\"><Name><![CDATA[#{name}]]></Name><Title><![CDATA[#{title}]]></Title></Layer>" }
    %(<?xml version="1.0"?><WMS_Capabilities><Capability><Layer><Title>root</Title>#{items.join}</Layer></Capability></WMS_Capabilities>)
  end

  def outlook_area(cat, prob, from_day, to_day)
    ms = ->(days) { (Time.current.utc.beginning_of_day + days.days).to_i * 1000 }
    { features: [{ attributes: { cat:, prob: prob.to_f, start_date: ms[from_day], end_date: ms[to_day] } }] }
  end

  def period(name, start, length)
    { name:, startTime: start.iso8601, endTime: (start + length).iso8601, isDaytime: false, temperature: 30,
      probabilityOfPrecipitation: { value: nil }, windSpeed: "10 mph", windDirection: "NW", shortForecast: "Cloudy", detailedForecast: "Cloudy." }
  end

  def alerts_body(*alerts) = { type: "FeatureCollection", features: alerts.map { |a| { id: a[:id], properties: a, geometry: nil } } }

  def nws_alert(id, event: "Tornado Warning", severity: "Extreme", type: "Alert", follows: [], parameters: {}, status: "Actual", expires: 30.minutes.from_now)
    { id:, event:, severity:, status:, messageType: type, headline: "#{event} issued", areaDesc: "New York", description: "Take cover",
      expires: expires.iso8601, references: follows.map { { identifier: _1 } }, parameters: }
  end
end

class ActiveSupport::TestCase
  include WeatherFixtures
  include ActiveJob::TestHelper

  setup do
    Rails.cache.clear
    Upstream.transport = fake_web
    @pushes = []
    @push_reply = [200, "{}"]
    Push.transport = lambda do |url, body, _headers|
      next [200, { access_token: "t", expires_in: 3600 }.to_json] if url == Push::TOKEN_URL

      @pushes << JSON.parse(body)["message"]
      @push_reply
    end
    self.class.push_keys(true)
  end

  teardown { self.class.push_keys(false) }

  TEST_KEY = OpenSSL::PKey::RSA.new(2048).to_pem

  def self.push_keys(on)
    Push.reset!
    ENV["FIREBASE_CREDENTIALS"] = on ? { project_id: "demo", client_email: "a@demo", private_key: TEST_KEY }.to_json : nil
  end

  def phone(push: "push-1", **place)
    device, token = Device.register(platform: "android", push_token: push)
    device.places.create!({ name: "Home", lat: 40.713, lon: -74.006 }.merge(place))
    [device, token]
  end

  def poll(*alerts)
    fake_web.on(%r{/alerts/active}, alerts_body(*alerts))
    perform_enqueued_jobs { PollAlertsJob.perform_now }
  end
end
