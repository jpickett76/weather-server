# Runs every minute. Asks NWS about each watched location and queues a notification for anything new.
class PollAlertsJob < ApplicationJob
  limits_concurrency to: 1, key: "poll_alerts", duration: 5.minutes, on_conflict: :discard

  LOOKUPS_AT_ONCE = 4

  def perform
    return Heartbeat.beat("alerts") unless Push.configured?

    places = Place.watched.includes(:device).group_by(&:point)
    failures = places.keys.each_slice(LOOKUPS_AT_ONCE).flat_map do |points|
      lookups = points.map { |point| [point, Thread.new { look_up(point) }] }
      lookups.filter_map { |point, thread| handle(point, thread.value, places[point]) }
    end
    # One bad location shouldn't look like a full outage. Each place also keeps its own last-checked time.
    Heartbeat.beat("alerts", error: failures.size == places.size ? failures.first : nil)
  end

  private

  # Runs in a thread: network only, no database.
  def look_up(point)
    Upstream.fetch(Nws.alerts_url(point))
  rescue StandardError => e
    e
  end

  # Returns an error message, or nil if all went well.
  def handle(point, body, places)
    raise body if body.is_a?(StandardError)

    CachedResponse.store(Nws.alerts_url(point), body)
    alerts = Nws.parse_alerts(body)
    places.each { |place| AlertNotifier.new(place).process(alerts) }
    Place.where(id: places.map(&:id)).update_all(alerts_checked_at: Time.current)
    nil
  rescue StandardError => e
    Rails.logger.error("Alert check failed: #{e.class}: #{e.message}")
    e.message
  end
end
