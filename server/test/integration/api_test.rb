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
    assert Time.iso8601(data["future"].first["time"]) > Time.iso8601(data["past"].last["time"])
  end

  test "radar still shows the past hour if the forecast run is missing" do
    sign_in
    data = api(:get, "radar")
    assert_equal 13, data["past"].size
    assert_empty data["future"]
    assert data["future_error"]
  end

  test "rivers are sorted by distance, without dead gauges" do
    sign_in
    gauge = ->(id, lat, time) { { geometry: { coordinates: [-74.0, lat] }, properties: { monitoring_location_id: id, value: "4.21", time: time.iso8601, approval_status: "Provisional" } } }
    fake_web.on(/latest-continuous/, { features: [gauge["USGS-2", 40.9, 1.hour.ago], gauge["USGS-1", 40.72, 1.hour.ago], gauge["USGS-3", 40.71, 3.days.ago]] })
    fake_web.on(/USGS-1/, { properties: { monitoring_location_name: "HUDSON RIVER" } })
    gauges = api(:get, "rivers", lat: 40.7128, lon: -74.0060)["gauges"]
    assert_equal ["Hudson River", "USGS-2"], gauges.map { _1["name"] }
    assert_equal 4.21, gauges.first["gauge_height_ft"]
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
