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
  MRMS = "https://opengeo.ncep.noaa.gov/geoserver/conus/conus_bref_qcd/ows"
  MRMS_LAYER = "conus_bref_qcd"
  STEP = 5.minutes # spacing between frames in the past hour

  def as_json(*)
    past, source = mrms_frames || [iem_frames, "nexrad"]
    future, error = future_frames(after: past.last[:time])
    credit = source == "mrms" ? "Radar: NOAA MRMS" : "Radar: NWS NEXRAD via Iowa Environmental Mesonet"
    { past:, future:, future_error: error, source:, overlays:,
      credit: "#{credit}. Future radar: NOAA HRRR model via Iowa Environmental Mesonet." }.as_json
  end

  private

  # Extra map layers the app can switch on over the radar, all NOAA WMS services.
  OVERLAYS = "https://mapservices.weather.noaa.gov"
  NHC = "#{OVERLAYS}/tropical/rest/services/tropical/NHC_tropical_weather/MapServer"

  def overlays
    list = [
      { id: "warnings", name: "Warnings and watches", on: true,
        url: "#{OVERLAYS}/eventdriven/services/WWA/watch_warn_adv/MapServer/WMSServer", layers: "1" },
      { id: "storm_risk", name: "Severe storm risk today", on: false,
        url: "#{OVERLAYS}/vector/services/outlooks/SPC_wx_outlks/MapServer/WMSServer", layers: "1" }
    ]
    hurricane_layers = tropical_layers
    list << { id: "tropical", name: "Hurricanes", on: false, url: NHC.sub("/rest/services/", "/services/") + "/WMSServer", layers: hurricane_layers } if hurricane_layers
    list
  end

  # NHC keeps separate layers for each storm "slot" (AT1-AT5, EP1-EP5, CP1-CP5). Ask which are the cones, tracks,
  # forecast points and coastal warnings, so every active storm shows.
  def tropical_layers
    layers = Upstream.get("#{NHC}?f=json", ttl: 1.day, max_stale: 30.days).body.fetch("layers", [])
    ids = layers.select { _1["name"].to_s.match?(/Forecast (Cone|Track|Points)|Watch-Warning/) }.map { _1["id"] }
    ids.join(",").presence
  rescue Upstream::Error, KeyError
    nil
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

    [picked.map { |t| { time: t, wms: { url: MRMS, layers: MRMS_LAYER, time: t.utc.iso8601(3) } } }, "mrms"]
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

  def tiles(cache, layer) = "#{HOST}/#{cache}/tile.py/1.0.0/#{layer}/{z}/{x}/{y}.png"
end
