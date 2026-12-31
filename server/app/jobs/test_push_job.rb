# A test alert sent a little later, so the person has time to close the app and see it arrive as a real notification
# (while the app is open on screen, the browser hands alerts to the app instead).
class TestPushJob < ApplicationJob
  discard_on ActiveJob::DeserializationError # the phone was removed meanwhile

  def perform(device)
    return unless device.push_token && Push.configured?

    Push.deliver(token: device.push_token, title: "Test alert", body: "Weather alerts are working on this phone, even with the app closed.")
  rescue Push::DeadToken
    device.update!(push_token: nil)
  rescue Push::Retry, Push::Rejected => e
    Rails.logger.warn("Test alert failed: #{e.message}")
  end
end
