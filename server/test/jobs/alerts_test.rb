require "test_helper"

class AlertsTest < ActiveSupport::TestCase
  test "sends a new alert once, however often it is seen" do
    phone
    3.times { poll nws_alert("a1") }
    assert_equal ["Tornado Warning: Home"], @pushes.map { _1["notification"]["title"] }
    assert_equal "time-sensitive", @pushes.first.dig("apns", "payload", "aps", "interruption-level")
    assert_equal "sent", AlertDelivery.sole.status
    assert Place.sole.alerts_checked_at
    assert Heartbeat.sole.last_success_at
  end

  test "the same alert gets the same tag on every server, so a phone using two servers shows it once" do
    phone
    poll nws_alert("a1")
    first = @pushes.sole
    tag = first.dig("android", "notification", "tag")
    assert_match(/\A\h{32}\z/, tag)
    assert_equal tag, first.dig("android", "collapse_key")
    assert_equal tag, first.dig("apns", "headers", "apns-collapse-id")
    assert_equal tag, first.dig("webpush", "headers", "Topic")
    assert_equal tag, first.dig("webpush", "notification", "tag")

    # A second server has its own database, so its row IDs differ. The tag must not.
    AlertDelivery.delete_all
    Place.sole.destroy!
    phone push: "push-2"
    poll nws_alert("a1")
    assert_equal tag, @pushes.last.dig("android", "notification", "tag")

    # A different alert, or the same alert at a different place, gets its own tag.
    poll nws_alert("a2")
    phone push: "push-3", lat: 41
    poll nws_alert("a1")
    tags = @pushes.map { _1.dig("android", "notification", "tag") }
    assert_equal 4, tags.size # a1 here, a1 on the "second server", a2, and a1 at the new place
    assert_equal [tag, tag], tags.first(2)
    assert_equal 3, tags.uniq.size
  end

  test "a test push has no tag" do
    Push.deliver(token: "x", title: "Test alert", body: "hi")
    assert_nil @pushes.sole.dig("android", "notification", "tag")
    assert_nil @pushes.sole.dig("apns", "headers", "apns-collapse-id")
    refute @pushes.sole["webpush"].key?("notification")
  end

  test "stays quiet for routine updates but buzzes when a storm gets worse" do
    phone
    poll nws_alert("a1", severity: "Severe")
    poll nws_alert("a2", severity: "Severe", type: "Update", follows: ["a1"])
    assert_equal 1, @pushes.size
    poll nws_alert("a3", severity: "Severe", type: "Update", follows: ["a2"], parameters: { tornadoDamageThreat: ["CATASTROPHIC"] })
    assert_equal 2, @pushes.size
  end

  test "an update to an alert we never saw is still news" do
    phone
    poll nws_alert("a2", type: "Update", follows: ["a1"])
    assert_equal 1, @pushes.size
  end

  test "ignores tests, cancellations, expired alerts and anything below the chosen level" do
    phone min_severity: "Severe"
    poll nws_alert("t", status: "Test"), nws_alert("c", type: "Cancel"), nws_alert("e", expires: 1.minute.ago), nws_alert("m", severity: "Moderate")
    assert_empty @pushes
  end

  test "each watched location is looked up once, and only watched ones" do
    phone push: "p1"
    phone push: "p2"
    phone push: nil, lat: 41
    phone push: "p3", lat: 42, alerts_enabled: false
    poll nws_alert("a1")
    assert_equal 2, @pushes.size
    assert_equal 1, fake_web.calls.size
  end

  test "an outage is recorded and the alert goes out once service returns" do
    phone
    fake_web.down(%r{/alerts/active})
    PollAlertsJob.perform_now
    assert_nil Heartbeat.sole.last_success_at
    assert_match "Could not reach", Heartbeat.sole.last_error
    assert_nil Place.sole.alerts_checked_at
    poll nws_alert("a1")
    assert_equal 1, @pushes.size
    assert_nil Heartbeat.sole.last_error
  end

  test "one broken location doesn't stop the others" do
    phone push: "p1", lat: 10
    phone push: "p2"
    fake_web.on(%r{/alerts/active}, alerts_body(nws_alert("a1"))).on(/point=10/, "oops", status: 500)
    perform_enqueued_jobs { PollAlertsJob.perform_now }
    assert_equal ["p2"], @pushes.map { _1["token"] }
    assert Heartbeat.sole.last_success_at
  end

  test "retries when Firebase is down, then sends" do
    phone
    @push_reply = [503, "{}"]
    fake_web.on(%r{/alerts/active}, alerts_body(nws_alert("a1")))
    PollAlertsJob.perform_now
    perform_enqueued_jobs(only: SendAlertJob) rescue nil
    assert_equal "pending", AlertDelivery.sole.status
    @push_reply = [200, "{}"]
    perform_enqueued_jobs(only: SendAlertJob)
    assert_equal "sent", AlertDelivery.sole.status
  end

  test "stops pushing to a phone that removed the app" do
    device, = phone
    @push_reply = [404, { error: { details: [{ errorCode: "UNREGISTERED" }] } }.to_json]
    poll nws_alert("a1")
    assert_nil device.reload.push_token
    assert_equal "failed", AlertDelivery.sole.status
  end

  test "without push keys nothing is looked up or marked as sent" do
    phone
    self.class.push_keys(false)
    poll nws_alert("a1")
    assert_empty fake_web.calls
    assert_equal 0, AlertDelivery.count
  end

  test "clean up runs" do
    phone
    poll nws_alert("a1")
    travel 61.days
    CleanUpJob.perform_now
    assert_equal [0, 0], [AlertDelivery.count, CachedResponse.count]
  end
end
