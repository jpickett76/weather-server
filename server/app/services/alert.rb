# One NWS watch, warning or advisory.
class Alert
  THREATS = { "CONSIDERABLE" => 2, "DESTRUCTIVE" => 3, "CATASTROPHIC" => 3 }.freeze
  THREAT_KEYS = %w[tornadoDamageThreat thunderstormDamageThreat flashFloodDamageThreat].freeze

  def initialize(properties, geometry = nil)
    @p = properties
    @geometry = geometry
  end

  def id = @p["id"]
  def event = @p["event"]
  def severity = @p["severity"]
  def headline = @p.dig("parameters", "NWSheadline")&.first || @p["headline"]
  def ends_at = parse(@p["ends"]) || expires_at
  def expires_at = parse(@p["expires"])
  def update? = @p["messageType"] == "Update"
  def previous_ids = Array(@p["references"]).filter_map { |r| r["identifier"] }

  # "Unknown" severity is treated as Moderate so it isn't silently dropped.
  def level = Place::LEVELS.index(severity) || 1

  # Goes up when a storm gets worse, even if the alert keeps the same name.
  def rank
    threat = THREAT_KEYS.flat_map { |key| Array(@p.dig("parameters", key)) }.filter_map { |v| THREATS[v] }.max || 0
    observed = Array(@p.dig("parameters", "tornadoDetection")).include?("OBSERVED") ? 1 : 0
    level * 10 + threat * 2 + observed
  end

  def live?
    @p["status"] == "Actual" && @p["messageType"] != "Cancel" && (expires_at.nil? || expires_at.future?)
  end

  def as_json(*)
    { id:, event:, severity:, urgency: @p["urgency"], certainty: @p["certainty"], headline:, area: @p["areaDesc"],
      description: @p["description"], instruction: @p["instruction"], onset: @p["onset"], ends: ends_at&.iso8601,
      sender: @p["senderName"], polygon: @geometry }.as_json
  end

  private

  def parse(value) = value.present? ? Time.iso8601(value) : nil
end
