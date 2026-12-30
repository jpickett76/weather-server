# Addresses of the radar map pictures: the past hour as measured, then up to 18 hours ahead as
# simulated by NOAA's HRRR model. Iowa State University hosts the pictures and the app loads
# them directly, so map traffic never touches this server.
# https://mesonet.agron.iastate.edu/ogc/ and https://mesonet.agron.iastate.edu/GIS/model.phtml
class RadarFrames
  HOST = "https://mesonet.agron.iastate.edu"
  LATEST_RUN = "#{HOST}/data/gis/images/4326/hrrr/refd_1080.json"
  STEP = 5.minutes

  def as_json(*)
    past = past_frames
    future, error = future_frames(after: past.last[:time])
    { past:, future:, future_error: error, credit: "Radar: NWS NEXRAD. Future radar: NOAA HRRR model. Tiles: Iowa Environmental Mesonet." }.as_json
  end

  private

  def past_frames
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
