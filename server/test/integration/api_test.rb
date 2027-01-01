require "test_helper"

class ApiTest < ActionDispatch::IntegrationTest
  def sign_in
    _, @token = phone
  end

  def api(verb, path, **params)
    send(verb, "/v1/#{path}", params:, as: verb == :get ? nil : :json, headers: { "Authorization" => "Bearer #{@token}" })
    response.body.presence && JSON.parse(response.body)
  end

  test "an invite code registers a phone, then runs out" do
    invite = Invite.create!(label: "Family")
    post "/v1/devices", params: { invite_code: invite.code.downcase.delete("-"), platform: "ios" }, as: :json
    assert_response :created
    @token = response.parsed_body["token"]
    api :get, "places"
    assert_response :ok
    post "/v1/devices", params: { invite_code: invite.code, platform: "ios" }, as: :json
    assert_response :forbidden
  end

  test "a bad platform doesn't use up the invite" do
    invite = Invite.create!
    post "/v1/devices", params: { invite_code: invite.code, platform: "toaster" }, as: :json
    assert_response :unprocessable_content
    assert_equal 0, invite.reload.uses
  end

  test "guessing invite codes gets blocked" do
    11.times { post "/v1/devices", params: { invite_code: "NOPE", platform: "ios" }, as: :json }
    assert_response :too_many_requests
  end

  test "everything but status needs a registered phone" do
    %w[weather alerts radar rivers places device].each do |path|
      get "/v1/#{path}"
      assert_response :unauthorized, path
    end
    get "/v1/status"
    assert_response :ok
    assert_equal false, response.parsed_body["alerts_ok"]
    get "/up"
    assert_response :ok
  end

  test "status says alerts are fine only while checks keep succeeding" do
    Heartbeat.beat("alerts")
    get "/v1/status"
    assert response.parsed_body["alerts_ok"]
    travel 6.minutes
    get "/v1/status"
    assert_not response.parsed_body["alerts_ok"]
  end

  test "weather comes back complete, in US units" do
    sign_in
    fake_web.on(%r{/alerts/active}, alerts_body(nws_alert("a1")))
    data = api(:get, "weather", lat: 40.7128, lon: -74.0060)
    assert_response :ok
    assert_empty data["errors"]
    assert_equal "New York", data.dig("place", "city")
    now = data["current"]
    assert_equal ["KNYC", 32, 25, 10, 29.92, 10.0, 55], now.values_at("station", "temperature", "feels_like", "wind_mph", "pressure_inhg", "visibility_miles", "humidity")
    assert_equal [23, nil], data["hourly"].map { _1["feels_like"] }
    assert_equal 25, data["hourly"].first["gust_mph"]
    assert_equal [0.5], data["amounts"]["rain"].map { _1["inches"] }
    assert_equal [2.0], data["amounts"]["snow"].map { _1["inches"] }
    assert_equal "Tornado Warning", data["alerts"].first["event"]
  end

  test "one failing service leaves a gap, not a crash, and alerts are never faked as clear" do
    sign_in
    fake_web.down(%r{/alerts/active}).on(/hourly$/, "", status: 500)
    data = api(:get, "weather", lat: 40.7128, lon: -74.0060)
    assert_response :ok
    assert_nil data["alerts"]
    assert_nil data["hourly"]
    assert_equal %w[alerts hourly], data["errors"].keys.sort
    assert data["daily"]
  end

  test "a short outage shows the last forecast, marked stale" do
    sign_in
    api :get, "weather", lat: 40.7128, lon: -74.0060
    travel 1.hour
    fake_web.down(/./)
    data = api(:get, "weather", lat: 40.7128, lon: -74.0060)
    assert_response :ok
    assert data["stale"]
    assert_nil data["alerts"] # an hour is too old to trust for alerts
  end

  test "repeat requests use saved data" do
    sign_in
    2.times { api :get, "weather", lat: 40.7128, lon: -74.0060 }
    assert_equal fake_web.calls.uniq, fake_web.calls
  end

  test "bad or uncovered locations get clear errors" do
    sign_in
    api :get, "weather", lat: "abc", lon: 1
    assert_response :bad_request
    api :get, "weather", lat: 95, lon: 1
    assert_response :bad_request
    api :get, "weather"
    assert_response :bad_request
    fake_web.on(%r{/points/}, "{}", status: 404)
    api :post, "places", name: "Paris", lat: 48.85, lon: 2.35
    assert_response :not_found
    assert_equal 1, Place.count
  end

  test "places can be added, changed and removed, but only your own" do
    sign_in
    place = api(:post, "places", name: "Cabin", lat: 44.1, lon: -73.9, min_severity: "Severe")
    assert_response :created
    assert_equal false, api(:patch, "places/#{place['id']}", alerts_enabled: false)["alerts_enabled"]
    other = phone(push: "push-2").first.places.sole
    api :delete, "places/#{other.id}"
    assert_response :not_found
    api :delete, "places/#{place['id']}"
    assert_response :no_content
    9.times { api :post, "places", name: "P", lat: 44, lon: -73 }
    api :post, "places", name: "One too many", lat: 44, lon: -73
    assert_response :unprocessable_content
  end

  test "push token moves to the newest install, and test push works" do
    old, = phone
    device, @token = phone(push: nil)
    api :patch, "device", push_token: "push-1"
    assert_response :ok
    assert_nil old.reload.push_token
    assert_equal "push-1", device.reload.push_token
    api :post, "device/test_push"
    assert_response :no_content
    assert_equal 1, @pushes.size
    api :delete, "device"
    api :get, "device"
    assert_response :unauthorized
  end

  test "radar lists the past hour and 18 hours ahead with no overlap" do
    sign_in
    travel_to Time.utc(2026, 12, 28, 20, 7)
    fake_web.on(/refd_1080.json/, { model_init_utc: "2026-12-28T18:00:00Z" })
    data = api(:get, "radar")
    assert_equal "nexrad", data["source"] # NOAA's MRMS isn't answering in this test, so Iowa State fills in
    assert_equal 13, data["past"].size
    assert_equal "2026-12-28T20:00:00.000Z", data["past"].last["time"]
    assert_equal "2026-12-28T20:15:00.000Z", data["future"].first["time"]
    assert_includes data["future"].first["tiles"], "hrrr::REFP-F0135-202612281800/{z}/{x}/{y}.png"
    assert data["future"].first["tiles"].start_with?("https://iem.weather.im/cache/") # no redirect for browsers to trip on
    assert_equal "2026-12-29T12:00:00.000Z", data["future"].last["time"]
  end

  test "the weeks after the 7-day forecast come from NOAA's outlooks" do
    sign_in
    outlook = api(:get, "weather", lat: 40.7128, lon: -74.0060)["outlook"]
    today = Time.current.utc.to_date # the fake outlook runs from 6 to 10 days after today
    assert_equal ["6-10 days", "8-14 days"], outlook.map { _1["period"] }
    assert_equal({ "category" => "Above", "summary" => "Warmer than normal", "probability" => 70 }, outlook[0]["temperature"])
    assert_equal "Drier than normal", outlook[0]["precipitation"]["summary"]
    assert_equal [(today + 6).iso8601, (today + 10).iso8601], outlook[0].values_at("start", "end")
    assert_equal({ "category" => "EC", "summary" => "Equal chances", "probability" => nil }, outlook[1]["temperature"])
    assert_equal "Wetter than normal", outlook[1]["precipitation"]["summary"]
  end

  test "an outlook outage leaves the rest of the weather alone" do
    sign_in
    fake_web.down(/outlooks/)
    data = api(:get, "weather", lat: 40.7128, lon: -74.0060)
    assert_nil data["outlook"]
    assert data["errors"]["outlook"]
    assert data["daily"]
  end

  test "past radar is NOAA's MRMS, about every 5 minutes, when its map service answers" do
    sign_in
    travel_to Time.utc(2026, 12, 30, 20, 0, 30)
    times = (0..35).map { |i| (Time.current - 70.minutes + i * 2.minutes).utc.iso8601(3) }
    fake_web.on(/GetCapabilities/, %(<WMS_Capabilities><Layer><Dimension name="time" default="x" units="ISO8601">#{times.join(',')}</Dimension></Layer></WMS_Capabilities>))
    fake_web.on(/refd_1080.json/, { model_init_utc: "2026-12-30T18:00:00Z" })
    data = api(:get, "radar")
    assert_equal "mrms", data["source"]
    gaps = data["past"].each_cons(2).map { |a, b| Time.iso8601(b["time"]) - Time.iso8601(a["time"]) }
    assert gaps.all? { _1.between?(4.5.minutes, 6.minutes) }, gaps.inspect
    assert Time.iso8601(data["past"].first["time"]) > 66.minutes.ago
    assert_equal times.last, data["past"].last["wms"]["time"]
    assert_equal "conus_bref_qcd", data["past"].last["wms"]["layers"]
    assert_equal ["conus_pcpn_typ", times.last], data["past"].last["type_wms"].values_at("layers", "time") # rain or snow, same moment
    assert Time.iso8601(data["future"].first["time"]) > Time.iso8601(data["past"].last["time"])
  end

  test "radar still shows the past hour if the forecast run is missing" do
    sign_in
    data = api(:get, "radar")
    assert_equal 13, data["past"].size
    assert_empty data["future"]
    assert data["future_error"]
  end

  test "rivers are sorted by distance, with flood status, forecast and flood stages, without dead gauges" do
    sign_in
    reading = ->(ft, category) { { primary: ft, primaryUnit: "ft", floodCategory: category, validTime: "2026-12-30T23:15:00Z" } }
    none = { primary: -999, primaryUnit: "", floodCategory: "fcst_not_current", validTime: "0001-01-01T00:00:00Z" }
    fake_web.on(%r{nwps/v1/gauges\?}, { gauges: [
      { lid: "FAR1", name: "Far Creek", latitude: 40.9, longitude: -74.0, status: { observed: reading[3.1, "no_flooding"], forecast: none } },
      { lid: "NEAR1", name: "Hudson River at Here", latitude: 40.72, longitude: -74.0,
        status: { observed: reading[22.4, "action"], forecast: reading[27.0, "minor"] } },
      { lid: "DEAD1", name: "Broken Gauge", latitude: 40.71, longitude: -74.0,
        status: { observed: { primary: -999, primaryUnit: "", floodCategory: "obs_not_current" }, forecast: none } }
    ] })
    fake_web.on(%r{nwps/v1/gauges/NEAR1$}, { flood: { categories: { action: { stage: 21 }, minor: { stage: 26 }, moderate: { stage: 52 }, major: { stage: -9999 } } } })
    fake_web.on(%r{nwps/v1/gauges/FAR1$}, "", status: 404)
    gauges = api(:get, "rivers", lat: 40.7128, lon: -74.0060)["gauges"]
    assert_equal ["Hudson River at Here", "Far Creek"], gauges.map { _1["name"] }
    near = gauges.first
    assert_equal [22.4, "action", "Near flood stage"], near.values_at("stage_ft", "status", "status_name")
    assert_equal({ "stage_ft" => 27.0, "at" => "2026-12-30T23:15:00Z", "status" => "minor", "status_name" => "Minor flooding" }, near["forecast"])
    assert_equal({ "action" => 21, "minor" => 26, "moderate" => 52 }, near["flood_stages_ft"])
    assert_nil gauges.last["forecast"]
    assert_equal({}, gauges.last["flood_stages_ft"])
    assert_equal "https://water.noaa.gov/gauges/near1", near["url"]
  end

  test "severe storm risk takes the most serious area a place is in, for each of 3 days" do
    sign_in
    risk = api(:get, "weather", lat: 40.7128, lon: -74.0060)["storm_outlook"]
    assert_equal [1, 2, 3], risk.map { _1["day"] }
    assert_equal ["SLGT", 3, "Slight risk", "Scattered severe storms possible"], risk.first.values_at("code", "level", "name", "meaning")
    assert_equal "2026-12-31T12:00:00Z", risk.first["expires"]
    fake_web.on(%r{SPC_wx_outlks/MapServer/9/query}, { features: [] })
    Rails.cache.clear
    CachedResponse.delete_all
    risk = api(:get, "weather", lat: 40.7128, lon: -74.0060)["storm_outlook"]
    assert_equal ["NONE", 0, "No thunderstorms expected"], risk[1].values_at("code", "level", "name")
  end

  test "active hurricanes come nearest first, in miles per hour" do
    sign_in
    fake_web.on(/CurrentStorms\.json/, { activeStorms: [
      { id: "ep012027", name: "Far", classification: "TS", intensity: "50", latitudeNumeric: 15.0, longitudeNumeric: -120.0 },
      { id: "al012027", name: "Ana", classification: "HU", intensity: "100", pressure: "960", movementDir: 315, movementSpeed: "10",
        latitudeNumeric: 30.0, longitudeNumeric: -75.0, publicAdvisory: { url: "https://www.nhc.noaa.gov/text/MIATCPAT1.shtml" } }
    ] })
    storms = api(:get, "weather", lat: 40.7128, lon: -74.0060)["tropical"]
    assert_equal %w[Ana Far], storms.map { _1["name"] }
    ana = storms.first
    assert_equal ["Hurricane", 3, 115, "NW at 12 mph", 960], ana.values_at("kind", "category", "wind_mph", "moving", "pressure_mb")
    assert_in_delta 740, ana["distance_miles"], 20
    assert_nil storms.last["category"]
  end

  test "air quality comes from AirNow's public file for the nearest reporting area, no key needed" do
    sign_in
    aq = api(:get, "weather", lat: 40.7128, lon: -74.0060)["air_quality"]
    assert_equal "New York City, NY", aq["area"]
    assert_nil aq["forecast_area"] # the same area has forecasts
    assert_equal 1, aq["distance_miles"]
    assert_equal({ "aqi" => 62, "level" => 2, "category" => "Moderate", "pollutant" => "Fine particles (smoke, haze)" }, aq["current"])
    assert_equal %w[Moderate Good], aq["pollutants"].map { _1["category"] }
    assert_equal [Date.current.iso8601, (Date.current + 1).iso8601], aq["forecast"].map { _1["date"] }
    today = aq["forecast"].first
    assert_equal [nil, 3, "Unhealthy for sensitive groups", true, "Smoke from fires."],
                 today.values_at("aqi", "level", "category", "action_day", "discussion")
    assert_equal "Good", aq["forecast"].last["category"]
  end

  test "the forecast can come from a bigger area nearby when the nearest monitor has none" do
    sign_in
    d = (Date.current).strftime("%m/%d/%y")
    y = (Date.current - 1).strftime("%m/%d/%y")
    fake_web.on(/reportingarea\.dat/, [
      "#{d}|#{d}||CST|0|O|Y|Beatrice|NE|40.27|-96.75|PM2.5|22|Good|No||Agency",
      "#{y}|#{d}||CST|1|F|Y|Lincoln|NE|40.81|-96.68|PM2.5|30|Good|No||Agency", # issued yesterday, so day 1
      "#{y}|#{d}||CST|1|F|Y|Far City|NE|43.5|-96.68|PM2.5|90|Moderate|No||Agency"
    ].join("\n"))
    aq = api(:get, "weather", lat: 39.68, lon: -97.08)["air_quality"]
    assert_equal ["Beatrice, NE", "Lincoln, NE", 81], aq.values_at("area", "forecast_area", "forecast_distance_miles")
    assert_equal ["Good"], aq["forecast"].map { _1["category"] }
  end

  test "no air quality when no reporting area is within 75 miles" do
    sign_in
    data = api(:get, "weather", lat: 45.0, lon: -100.0)
    assert_nil data["air_quality"]
    assert_not data["errors"].key?("air_quality")
  end

  test "radar includes the latest satellite clouds, with addresses that change every 5 minutes" do
    sign_in
    fake_web.on(/refd_1080.json/, { model_init_utc: "2027-01-01T14:00:00Z" })
    travel_to Time.utc(2027, 1, 1, 15, 2) do
      clouds = api(:get, "radar")["clouds"]
      assert_equal "https://iem.weather.im/cache/tile.py/1.0.0/goes_east_conus_ch13/{z}/{x}/{y}.png?v=5996052", clouds["infrared"]
      assert_match %r{/goes_east_conus_ch02/\{z\}/\{x\}/\{y\}\.png\?v=5996052\z}, clouds["visible"]
      assert_equal 8, clouds["max_native_zoom"]
      travel 5.minutes
      refute_equal clouds["infrared"], api(:get, "radar")["clouds"]["infrared"]
    end
  end

  test "radar map layers are found by name, not by NOAA's layer numbers" do
    sign_in
    overlays = api(:get, "radar")["overlays"].index_by { _1["id"] }
    assert_equal %w[warnings fronts fronts_2 fronts_3 storm_risk tropical], overlays.keys
    assert_empty overlays.values.select { _1["on"] }, "every layer starts switched off"
    assert_equal "0", overlays["warnings"]["layers"] # watches too, not "CurrentWarnings"
    assert_equal "34,35", overlays["fronts"]["layers"]
    assert_equal "22,23", overlays["fronts_2"]["layers"]
    assert_equal "25", overlays["storm_risk"]["layers"]
    assert_equal "26,27,28,29", overlays["tropical"]["layers"]
    assert overlays.values.all? { _1["url"].end_with?("/MapServer/WMSServer") && !_1["url"].include?("/rest/") }
  end

  test "current conditions say whether pressure is rising or falling over 3 hours" do
    sign_in
    ob = ->(ago, pa) { { properties: { timestamp: (20.minutes.ago - ago).iso8601, barometricPressure: { value: pa } } } }
    fake_web.on(%r{KNYC/observations\?limit}, { features: [ob[0, 101_325], ob[1.hour, 101_400], ob[3.hours, 101_600], ob[5.hours, 101_700]] })
    current = api(:get, "weather", lat: 40.7128, lon: -74.0060)["current"]
    assert_equal "falling", current["pressure_trend"]
    assert_equal(-0.08, current["pressure_change_inhg"])
  end

  test "no pressure history means no trend, not an error" do
    sign_in
    data = api(:get, "weather", lat: 40.7128, lon: -74.0060)
    assert data["current"]
    assert_nil data["current"]["pressure_trend"]
  end

  test "pressure is forecast hour by hour, from NOAA's GFS via Open-Meteo, and added to the hourly forecast" do
    sign_in
    data = api(:get, "weather", lat: 40.7128, lon: -74.0060)
    hours = data["pressure"]["hours"]
    assert_match "Open-Meteo", data["pressure"]["credit"]
    assert_equal Time.current.utc.beginning_of_hour.iso8601, hours.first["time"] # nothing from the past
    assert_equal 45, hours.size # 46 from this hour on, less the gap
    assert_equal 30.06, hours.first["inhg"] # 1018 hPa
    assert_equal 30.06, data["hourly"].first["pressure_inhg"] # the hourly forecast starts this hour too
    assert_match "latitude=40.713", fake_web.calls.grep(/open-meteo/).first
  end

  test "without the pressure forecast, the hourly forecast still loads" do
    sign_in
    fake_web.down(/open-meteo/)
    data = api(:get, "weather", lat: 40.7128, lon: -74.0060)
    assert_nil data["pressure"]
    assert data["errors"]["pressure"]
    assert data["hourly"].any?
    assert_nil data["hourly"].first["pressure_inhg"]
  end

  test "the radar's base map is CARTO's when the server has a key, and OpenStreetMap's otherwise" do
    sign_in
    map = api(:get, "radar")["basemap"]
    assert_equal ["openstreetmap", nil], [map["provider"], map["light"]["labels"]]
    assert_match "tile.openstreetmap.org", map["dark"]["base"]

    ENV["CARTO_BASEMAP_API_KEY"] = "k3y with spaces"
    map = api(:get, "radar")["basemap"]
    assert_equal "carto", map["provider"]
    assert_equal "https://{s}.basemaps.cartocdn.com/dark_nolabels/{z}/{x}/{y}.png?key=k3y+with+spaces", map["dark"]["base"]
    assert_match "light_only_labels", map["light"]["labels"]
    assert_equal %w[a b c d], map["subdomains"]
  ensure
    ENV.delete("CARTO_BASEMAP_API_KEY")
  end

  test "a phone sees its invite's label and how full it is, can rename itself, and never sees other phones" do
    invite = Invite.create!(label: "Family", max_uses: 5)
    tokens = %w[ios android].map do |platform|
      post "/v1/devices", params: { invite_code: invite.code, platform:, name: "#{platform} phone" }, as: :json
      response.parsed_body["token"]
    end
    @token = tokens.first
    me = api(:get, "device")
    assert_equal({ "label" => "Family", "used" => 2, "max" => 5, "expires_at" => nil }, me["invite"])
    assert_equal "ios phone", me["name"]
    assert_not me.to_s.include?("android phone")

    api :patch, "device", name: "Jon's iPhone"
    assert_equal "Jon's iPhone", api(:get, "device")["name"]
    api :patch, "device", name: "x" * 81
    assert_response :unprocessable_content
  end

  test "a phone registered without an invite has no invite details" do
    sign_in
    assert_nil api(:get, "device")["invite"]
  end

  test "web push settings and the notification helper come from the server's Firebase settings" do
    get "/v1/push/config"
    assert_response :not_found # not set up

    ENV["FIREBASE_WEB_CONFIG"] = { apiKey: "AIza-public", projectId: "demo", messagingSenderId: "123", appId: "1:123:web:abc", extra: "x" }.to_json
    ENV["FIREBASE_VAPID_KEY"] = "BKey"
    get "/v1/push/config"
    assert_response :ok
    assert_equal({ "apiKey" => "AIza-public", "projectId" => "demo", "messagingSenderId" => "123", "appId" => "1:123:web:abc" }, response.parsed_body["web"])
    assert_equal "BKey", response.parsed_body["vapid_key"]

    get "/v1/push/sw.js"
    assert_response :ok
    assert_match "javascript", response.media_type
    assert_includes response.body, "showNotification" # every push shows a notification, even with the app open
    assert_not_includes response.body, "importScripts" # Firebase's own helper would hand pushes to an open app silently
    assert_not_includes response.body, "private_key"
    get "/v1/status"
    assert response.parsed_body["web_push"]
  ensure
    ENV.delete("FIREBASE_WEB_CONFIG")
    ENV.delete("FIREBASE_VAPID_KEY")
  end

  test "a test alert can be sent after a delay, so the app can be closed first" do
    device, @token = phone
    assert_enqueued_with(job: TestPushJob, args: [device]) do
      api :post, "device/test_push", delay: 15
    end
    assert_response :accepted
    assert_empty @pushes
    perform_enqueued_jobs(only: TestPushJob)
    assert_equal "Test alert", @pushes.sole.dig("notification", "title")
    api :post, "device/test_push", delay: 9999 # capped at a minute, not refused
    assert_response :accepted
  end

  test "a map layer service that's down is simply left out" do
    sign_in
    fake_web.down(/natl_fcst_wx_chart/)
    ids = api(:get, "radar")["overlays"].map { _1["id"] }
    assert_equal %w[warnings storm_risk tropical], ids
  end

  test "the web app can call from another address" do
    options "/v1/weather"
    assert_response :no_content
    get "/v1/weather"
    assert_equal "*", response.headers["access-control-allow-origin"]
  end

  test "finds places by city and state, sharing one cached lookup however it's typed" do
    sign_in
    fake_web.on(/nominatim/, [
      { lat: "39.7439", lon: "-97.0886", name: "Linn", address: { village: "Linn", county: "Washington County", state: "Kansas", postcode: "66953" } },
      { lat: "39.7440", lon: "-97.0890", name: "Linn", address: { village: "Linn", county: "Washington County", state: "Kansas" } },
      { lat: "38.4864", lon: "-91.8507", name: "Linn", address: { city: "Linn", state: "Missouri" } }
    ])
    results = api(:get, "geocode", q: "Linn, KS")["results"]
    assert_equal ["Linn, KS", "Linn, MO"], results.map { _1["name"] }
    assert_equal({ "name" => "Linn, KS", "detail" => "Washington County · 66953", "lat" => 39.7439, "lon" => -97.0886 }, results.first)
    assert_match "q=linn%2C+kansas", fake_web.calls.last
    assert_match "countrycodes=us", fake_web.calls.last

    api(:get, "geocode", q: "  linn,   kansas ")
    assert_equal 1, fake_web.calls.count { _1.include?("nominatim") }
  end

  test "place search turns abbreviations into state names and leaves everything else alone" do
    assert_equal "linn, kansas", Geocoder.normalize("Linn, KS")
    assert_equal "linn kansas", Geocoder.normalize("linn ks")
    assert_equal "66953", Geocoder.normalize(" 66953 ")
    assert_equal "new york", Geocoder.normalize("New York")
    assert_equal "springfield, zz", Geocoder.normalize("Springfield, ZZ")
  end

  test "place search needs something to search for, and is rate limited" do
    sign_in
    api :get, "geocode", q: "x"
    assert_response :bad_request
    fake_web.on(/nominatim/, [])
    9.times { |i| api :get, "geocode", q: "town #{i}" } # the rejected search above counts too
    assert_response :ok
    api :get, "geocode", q: "one more"
    assert_response :too_many_requests
  end
end
