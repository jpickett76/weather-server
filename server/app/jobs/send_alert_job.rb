class SendAlertJob < ApplicationJob
  self.enqueue_after_transaction_commit = false # the job lives in the same database, so save them together

  discard_on ActiveJob::DeserializationError
  retry_on Push::Retry, wait: 10.seconds, attempts: 12 do |job, error|
    job.arguments.first.update!(status: "failed", error: error.message)
  end

  def perform(delivery)
    return unless delivery.status == "pending"
    return delivery.update!(status: "expired") if delivery.expires_at&.past?

    device = delivery.place.device
    return delivery.update!(status: "failed", error: "Notifications are turned off") if device.push_token.nil?

    Push.deliver(token: device.push_token, title: delivery.title, body: delivery.body, expires_at: delivery.expires_at,
                 urgent: %w[Severe Extreme].include?(delivery.severity), tag: delivery.push_tag,
                 data: { alert_id: delivery.alert_id, place_id: delivery.place_id, severity: delivery.severity })
    delivery.update!(status: "sent", sent_at: Time.current, error: nil)
  rescue Push::DeadToken => e
    device.update!(push_token: nil)
    delivery.update!(status: "failed", error: e.message)
  rescue Push::Rejected => e
    delivery.update!(status: "failed", error: e.message)
  end
end
