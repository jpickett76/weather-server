# A map position rounded to about 100 yards. Rounding lets nearby requests share cached data.
class Point
  class Invalid < StandardError; end

  attr_reader :lat, :lon

  def self.parse(lat, lon)
    new(Float(lat), Float(lon))
  rescue ArgumentError, TypeError
    raise Invalid, "lat and lon must be numbers"
  end

  def initialize(lat, lon)
    @lat = lat.to_f.round(3)
    @lon = lon.to_f.round(3)
    raise Invalid, "lat and lon are out of range" unless @lat.between?(-90, 90) && @lon.between?(-180, 180)
  end

  def to_s = "#{lat},#{lon}"
  def ==(other) = other.is_a?(Point) && to_s == other.to_s
  alias eql? ==
  def hash = to_s.hash

  def miles_to(other)
    rad = Math::PI / 180
    a = Math.sin((other.lat - lat) * rad / 2)**2 +
        Math.cos(lat * rad) * Math.cos(other.lat * rad) * Math.sin((other.lon - lon) * rad / 2)**2
    (3958.8 * 2 * Math.asin(Math.sqrt(a))).round(1)
  end
end
