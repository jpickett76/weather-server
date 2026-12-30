# Turns "Linn, KS" or "66953" into positions, using OpenStreetMap's Nominatim.
# https://operations.osmfoundation.org/policies/nominatim/ asks for: a real User-Agent (Upstream sends one with the
# contact email), at most one request a second, results cached, and no search-as-you-type. So the app searches only
# when someone presses Search, each device is rate limited, and answers are kept for 30 days.
class Geocoder
  URL = "https://nominatim.openstreetmap.org/search"
  US_STATES = {
    "AL" => "Alabama", "AK" => "Alaska", "AZ" => "Arizona", "AR" => "Arkansas", "CA" => "California", "CO" => "Colorado",
    "CT" => "Connecticut", "DE" => "Delaware", "DC" => "District of Columbia", "FL" => "Florida", "GA" => "Georgia",
    "HI" => "Hawaii", "ID" => "Idaho", "IL" => "Illinois", "IN" => "Indiana", "IA" => "Iowa", "KS" => "Kansas",
    "KY" => "Kentucky", "LA" => "Louisiana", "ME" => "Maine", "MD" => "Maryland", "MA" => "Massachusetts", "MI" => "Michigan",
    "MN" => "Minnesota", "MS" => "Mississippi", "MO" => "Missouri", "MT" => "Montana", "NE" => "Nebraska", "NV" => "Nevada",
    "NH" => "New Hampshire", "NJ" => "New Jersey", "NM" => "New Mexico", "NY" => "New York", "NC" => "North Carolina",
    "ND" => "North Dakota", "OH" => "Ohio", "OK" => "Oklahoma", "OR" => "Oregon", "PA" => "Pennsylvania", "RI" => "Rhode Island",
    "SC" => "South Carolina", "SD" => "South Dakota", "TN" => "Tennessee", "TX" => "Texas", "UT" => "Utah", "VT" => "Vermont",
    "VA" => "Virginia", "WA" => "Washington", "WV" => "West Virginia", "WI" => "Wisconsin", "WY" => "Wyoming",
    "PR" => "Puerto Rico", "GU" => "Guam", "VI" => "U.S. Virgin Islands", "AS" => "American Samoa", "MP" => "Northern Mariana Islands"
  }.freeze
  ABBREVIATIONS = US_STATES.invert.freeze

  def self.search(text)
    query = normalize(text)
    raise Point::Invalid, "Type a city and state, or a ZIP code" if query.length < 2
    raise Point::Invalid, "That's too long to be a place name" if query.length > 100

    params = { q: query, countrycodes: "us,pr,gu,vi,as,mp", format: "jsonv2", addressdetails: 1, limit: 8 }
    results = Upstream.get("#{URL}?#{params.to_query}", ttl: 30.days, max_stale: 1.year).body
    results.filter_map { |r| place(r) }.uniq { _1[:name] }.first(5)
  end

  # "linn,  ks " -> "linn, kansas". Lower case so "Linn, KS" and "linn, ks" share one cached answer, and the state
  # spelled out because Nominatim matches full state names better than abbreviations.
  def self.normalize(text)
    words = text.to_s.squish.downcase
    words.sub(/(,|\s)\s*([a-z]{2})\z/) { "#{$1 == ',' ? ',' : ''} #{US_STATES[$2.upcase]&.downcase || $2}" }.squish
  end

  def self.place(r)
    a = r["address"] || {}
    town = a["city"] || a["town"] || a["village"] || a["hamlet"] || a["municipality"] || a["suburb"] || a["county"] || r["name"]
    state = ABBREVIATIONS[a["state"]] || a["state"]
    return if r["lat"].blank? || town.blank?

    { name: [town, state].compact.join(", "), detail: [a["county"], a["postcode"]].compact.join(" · ").presence,
      lat: r["lat"].to_f.round(4), lon: r["lon"].to_f.round(4) }
  end
end
