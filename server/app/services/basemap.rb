# The map under the radar. With a CARTO Basemaps key (free for non-commercial use: https://carto.com/basemaps/apikey)
# the app gets CARTO's muted maps, light or dark, with place names drawn above the radar. Without one, CARTO's tiles
# only show an "API key required" watermark, so the app falls back to OpenStreetMap's standard map, which needs no key.
# CARTO asks each project to use its own key, so it lives in this server's .env, not in the code. Map tiles are loaded
# by the phone, so the key does reach phones, as with any web map key.
module Basemap
  CARTO = "https://{s}.basemaps.cartocdn.com"
  CARTO_CREDIT = "© OpenStreetMap contributors © CARTO"

  module_function

  def as_json(*)
    key = ENV["CARTO_BASEMAP_API_KEY"].to_s.strip
    return openstreetmap if key.empty?

    query = "?#{{ key: }.to_query}"
    style = ->(name) { { base: "#{CARTO}/#{name}_nolabels/{z}/{x}/{y}.png#{query}", labels: "#{CARTO}/#{name}_only_labels/{z}/{x}/{y}.png#{query}" } }
    { provider: "carto", subdomains: %w[a b c d], light: style["light"], dark: style["dark"], credit: CARTO_CREDIT }.as_json
  end

  def openstreetmap
    osm = { base: "https://tile.openstreetmap.org/{z}/{x}/{y}.png", labels: nil }
    { provider: "openstreetmap", subdomains: [], light: osm, dark: osm, credit: "© OpenStreetMap contributors" }.as_json
  end
end
