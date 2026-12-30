# NWS grid values cover blocks of time written like "2026-12-28T06:00:00+00:00/PT6H".
class GridSeries
  def initialize(layer)
    @blocks = Array(layer && layer["values"]).map do |v|
      start, length = v["validTime"].split("/")
      from = Time.iso8601(start)
      [from...(from + ActiveSupport::Duration.parse(length)), v["value"]]
    end
  end

  def at(time) = @blocks.find { |range, _| range.cover?(time) }&.last

  def upcoming = @blocks.reject { |range, value| range.end.past? || value.nil? }
end
