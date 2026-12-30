require "test_helper"

class UpstreamTest < ActiveSupport::TestCase
  test "follows a redirect on the same site only" do
    fake_web.on("https://a.gov/x", "", status: 301, location: "/y").on("https://a.gov/y", { ok: 1 })
    assert_equal({ "ok" => 1 }, Upstream.fetch("https://a.gov/x"))
    fake_web.on("https://a.gov/z", "", status: 301, location: "https://evil.example/")
    assert_raises(Upstream::Unavailable) { Upstream.fetch("https://a.gov/z") }
  end

  test "a web page instead of data counts as an outage" do
    fake_web.on("https://a.gov/x", "<html>")
    assert_raises(Upstream::Unavailable) { Upstream.fetch("https://a.gov/x") }
  end

  test "distance is right" do
    assert_in_delta 2446, Point.new(40.713, -74.006).miles_to(Point.new(34.052, -118.244)), 10
  end
end
