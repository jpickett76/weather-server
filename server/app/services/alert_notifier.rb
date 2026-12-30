# Decides whether an alert is worth buzzing someone's phone.
class AlertNotifier
  def initialize(place) = @place = place

  def process(alerts)
    known = @place.alert_deliveries.where(alert_id: alerts.map(&:id)).pluck(:alert_id)
    alerts.sort_by { -_1.rank }.each do |alert|
      next if known.include?(alert.id) || !@place.wants?(alert)

      status = news?(alert) ? "pending" : "quiet"
      # The row and its job are saved together, so an alert can't be recorded without being sent.
      AlertDelivery.transaction do
        delivery = record(alert, status)
        SendAlertJob.perform_later(delivery) if status == "pending"
      end
    rescue ActiveRecord::RecordNotUnique
      next
    end
  end

  private

  # NWS reissues warnings often. Only buzz again if it changed type or got worse.
  def news?(alert)
    return true unless alert.update? && alert.previous_ids.any?

    previous = @place.alert_deliveries.where(alert_id: alert.previous_ids, event: alert.event)
    previous.empty? || alert.rank > previous.maximum(:rank)
  end

  def record(alert, status)
    @place.alert_deliveries.create!(alert_id: alert.id, event: alert.event, rank: alert.rank, status:, severity: alert.severity,
                                    title: "#{alert.event}: #{@place.name}", body: alert.headline.to_s.truncate(240),
                                    expires_at: alert.expires_at)
  end
end
