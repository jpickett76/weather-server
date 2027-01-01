# Where the app gets radar pictures: the past hour as measured, then up to 18 hours ahead as simulated by
# NOAA's HRRR model. The app loads the pictures straight from NOAA and Iowa State, so map traffic never
# touches this server.
#
# The past hour is NOAA's MRMS mosaic (Multi-Radar Multi-Sensor), the quality-controlled national radar that
# radar.weather.gov shows: ground clutter removed, a new frame about every 2 minutes, drawn sharp at any zoom.
# It comes as a WMS map service, so each frame has a WMS address and time instead of a tile template.
# If NOAA's map service doesn't answer, the past hour comes from Iowa State's NEXRAD composite instead.
# https://opengeo.ncep.noaa.gov/geoserver/www/index.html and https://mesonet.agron.iastate.edu/GIS/model.phtml
class RadarFrames
  HOST = "https://mesonet.agron.iastate.edu"
  LATEST_RUN = "#{HOST}/data/gis/images/4326/hrrr/refd_1080.json"
  # Iowa State serves its map tiles from iem.weather.im (its own domain) and redirects mesonet.agron.iastate.edu tile
  # addresses there. The redirect has no cross-site permission header, so a browser won't follow it for the web app:
  # point at the tile host directly.
  TILE_HOST = "https://iem.weather.im"
  MRMS = "https://opengeo.ncep.noaa.gov/geoserver/conus/conus_bref_qcd/ows"
  MRMS_LAYER = "conus_bref_qcd"
  # What's falling (rain, snow, hail) for the same moment. The app colours the radar with it. Its times are a little
  # different from the strength layer's, but NOAA's service answers with the nearest time it has.
  MRMS_TYPE = "https://opengeo.ncep.noaa.gov/geoserver/conus/conus_pcpn_typ/ows"
  MRMS_TYPE_LAYER = "conus_pcpn_typ"
  STEP = 5.minutes # spacing between frames in the past hour
  # Clouds from the GOES-East weather satellite, a new picture every 5 minutes. The app turns them into see-through
  # clouds under the radar: infrared (cold cloud tops, day and night) and visible light (low grey cloud, daytime only).
  # https://mesonet.agron.iastate.edu/ogc/
  CLOUD_LAYERS = { infrared: "goes_east_conus_ch13", visible: "goes_east_conus_ch02" }.freeze

  def as_json(*)
    past, source = mrms_frames || [iem_frames, "nexrad"]
    future, error = future_frames(after: past.last[:time])
    credit = source == "mrms" ? "Radar: NOAA MRMS" : "Radar: NWS NEXRAD via Iowa Environmental Mesonet"
    { past:, future:, future_error: error, source:, overlays:, clouds:, basemap: Basemap.as_json,
      credit: "#{credit}. Future radar: NOAA HRRR model via Iowa Environmental Mesonet. " \
              "Clouds: NOAA GOES-East via Iowa Environmental Mesonet." }.as_json
  end

  private

  # The tile addresses stay the same as the pictures change, so each 5 minutes gets its own "v" and the app fetches
  # the new picture instead of reusing the one it has.
  def clouds
    version = Time.current.to_i / STEP.to_i
    CLOUD_LAYERS.transform_values { "#{tiles('cache', _1)}?v=#{version}" }.merge(max_native_zoom: 8)
  end

  # Extra map layers the app can switch on over the radar, all NOAA WMS services.
  # A WMS service numbers its layers differently from the same service's REST listing (often in reverse), so each
  # layer is found by its title in the WMS service's own GetCapabilities, never by a hard-coded number.
  OVERLAYS = "https://mapservices.weather.noaa.gov"
  OVERLAY_LIST = [
    { id: "warnings", name: "Warnings and watches", on: false,
      service: "eventdriven/services/WWA/watch_warn_adv", titles: /\AWatchesWarnings\z/ },
    { id: "fronts", name: "Fronts, highs and lows today", on: false,
      service: "vector/services/outlooks/natl_fcst_wx_chart", titles: /\ADay 1 (Fronts|Highs and Lows)\z/ },
    { id: "fronts_2", name: "Fronts, highs and lows tomorrow", on: false,
      service: "vector/services/outlooks/natl_fcst_wx_chart", titles: /\ADay 2 (Fronts|Highs and Lows)\z/ },
    { id: "fronts_3", name: "Fronts, highs and lows in 2 days", on: false,
      service: "vector/services/outlooks/natl_fcst_wx_chart", titles: /\ADay 3 (Fronts|Highs and Lows)\z/ },
    { id: "storm_risk", name: "Severe storm risk today", on: false,
      service: "vector/services/outlooks/SPC_wx_outlks", titles: /\ADay 1 Categorical Outlook\z/ },
    # NHC keeps separate layers for each storm "slot" (AT1-AT5, EP1-EP5, CP1-CP5); show them all.
    { id: "tropical", name: "Hurricanes", on: false,
      service: "tropical/services/tropical/NHC_tropical_weather", titles: /Forecast (Cone|Track|Points)\z|Watch-Warning\z/ }
  ].freeze

  def overlays
    OVERLAY_LIST.filter_map do |o|
      url = "#{OVERLAYS}/#{o[:service]}/MapServer/WMSServer"
      names = wms_layers(url).select { |_, title| title.match?(o[:titles]) }.map(&:first)
      { id: o[:id], name: o[:name], on: o[:on], url:, layers: names.join(",") } if names.any?
    end
  end

  # [[name, title], ...] for every layer a WMS service offers. Layer lists rarely change, so they're kept a day.
  def wms_layers(url)
    Upstream.get("#{url}?request=GetCapabilities&service=WMS", ttl: 1.day, max_stale: 30.days,
                 headers: { "Accept" => "*/*" }, parse: ->(xml) { layer_titles(xml) }).body
  rescue Upstream::Error
    []
  end

  def layer_titles(xml)
    cdata = ->(s) { s.to_s.sub(/\A<!\[CDATA\[/, "").sub(/\]\]>\z/, "").strip }
    xml.scan(%r{<Layer[^>]*>\s*<Name>(.*?)</Name>\s*<Title>(.*?)</Title>}m).map { |n, t| [cdata[n], cdata[t]] }
  end

  # The last hour of MRMS times, about 5 minutes apart, newest last. nil if NOAA's map service isn't answering.
  def mrms_frames
    times = Upstream.get("#{MRMS}?service=WMS&version=1.3.0&request=GetCapabilities", ttl: 2.minutes, max_stale: 20.minutes,
                         headers: { "Accept" => "*/*" }, parse: ->(xml) { capability_times(xml) }).body
    picked = []
    times.map { Time.iso8601(_1) }.select { _1 > 65.minutes.ago }.sort.reverse_each do |t|
      picked.unshift(t) if picked.empty? || picked.first - t >= STEP - 30.seconds
    end
    return if picked.size < 3

    [picked.map do |t|
      { time: t, wms: { url: MRMS, layers: MRMS_LAYER, time: t.utc.iso8601(3) },
        type_wms: { url: MRMS_TYPE, layers: MRMS_TYPE_LAYER, time: t.utc.iso8601(3) } }
    end, "mrms"]
  rescue Upstream::Error, ArgumentError
    nil
  end

  def capability_times(xml)
    list = xml[%r{<Dimension name="time"[^>]*>([^<]+)</Dimension>}, 1] or raise Upstream::Unavailable, "NOAA radar listed no times"
    list.split(",").map(&:strip)
  end

  def iem_frames
    # The newest picture needs a few minutes to be put together, so start one step back.
    newest = Time.at((Time.current.to_i / STEP.to_i) * STEP.to_i).utc - STEP
    (0..12).map { |i| newest - (12 - i) * STEP }.map do |time|
      { time:, tiles: tiles("c", "ridge::USCOMP-N0Q-#{time.strftime('%Y%m%d%H%M')}") }
    end
  end

  def future_frames(after:)
    run = Time.iso8601(Upstream.get(LATEST_RUN, ttl: 5.minutes, max_stale: 3.hours).body.fetch("model_init_utc")).utc
    stamp = run.strftime("%Y%m%d%H%M")
    frames = (0..1080).step(15).map { |minute| [run + minute.minutes, minute] }.select { |time, _| time > after }
    # Model tiles are only served under /cache/; the short /c/ path answers 404 for them.
    [frames.map { |time, minute| { time:, tiles: tiles("cache", format("hrrr::REFP-F%04d-%s", minute, stamp)) } }, nil]
  rescue Upstream::Error, KeyError, ArgumentError => e
    [[], e.is_a?(Upstream::Error) ? e.message : "Future radar is not available right now"]
  end

  def tiles(cache, layer) = "#{TILE_HOST}/#{cache}/tile.py/1.0.0/#{layer}/{z}/{x}/{y}.png"
end
