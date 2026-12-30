require "net/http"

# Sends notifications through Firebase, which reaches Android, iPhone and web from one place.
# Set FIREBASE_CREDENTIALS to the service account JSON (raw or base64). Without it, push is off
# and everything else still works.
module Push
  class Retry < StandardError; end
  class DeadToken < StandardError; end
  class Rejected < StandardError; end

  SCOPE = "https://www.googleapis.com/auth/firebase.messaging"
  TOKEN_URL = "https://oauth2.googleapis.com/token"

  class << self
    attr_writer :transport # swapped out in tests

    def configured? = credentials.present?

    # tag: notifications with the same tag replace each other on the phone instead of stacking up.
    # Every server builds the same tag for the same alert, so a phone registered with two servers
    # (say, one at home and one at a relative's house) shows each alert once.
    def deliver(token:, title:, body:, data: {}, urgent: false, expires_at: nil, tag: nil)
      ttl = expires_at ? (expires_at - Time.current).to_i.clamp(60, 28.days.to_i) : 1.hour.to_i
      apns_headers = { "apns-priority" => "10", "apns-expiration" => (Time.current.to_i + ttl).to_s }
      web_headers = { "TTL" => ttl.to_s, "Urgency" => urgent ? "high" : "normal" }
      message = {
        token:, notification: { title:, body: }, data: data.transform_values(&:to_s),
        android: { priority: "HIGH", ttl: "#{ttl}s", collapse_key: tag,
                   notification: { channel_id: urgent ? "urgent_alerts" : "alerts", tag: }.compact }.compact,
        apns: { headers: tag ? apns_headers.merge("apns-collapse-id" => tag) : apns_headers,
                payload: { aps: { sound: "default", "interruption-level" => urgent ? "time-sensitive" : "active" } } },
        webpush: { headers: tag ? web_headers.merge("Topic" => tag) : web_headers, notification: ({ tag: } if tag) }.compact
      }
      status, reply = post("https://fcm.googleapis.com/v1/projects/#{credentials['project_id']}/messages:send",
                           { message: }.to_json, "Content-Type" => "application/json", "Authorization" => "Bearer #{access_token}")
      check(status, reply)
    end

    def reset! = (@credentials = @access_token = @token_expires_at = nil)

    private

    def check(status, reply)
      code = Array(reply.dig("error", "details")).filter_map { |d| d["errorCode"] }.first if reply["error"].is_a?(Hash)
      case status
      when 200 then true
      when 401
        @access_token = nil
        raise Retry, "Firebase sign-in expired"
      when 429, 500.. then raise Retry, "Firebase answered #{status}"
      else
        raise DeadToken, "App was removed from the phone" if code == "UNREGISTERED"

        raise Rejected, "Firebase refused the message (#{status} #{code})"
      end
    end

    def credentials
      @credentials ||= begin
        raw = ENV["FIREBASE_CREDENTIALS"].to_s.strip
        raw = raw.unpack1("m") if raw.present? && !raw.start_with?("{")
        raw.present? ? JSON.parse(raw) : nil
      end
    end

    def access_token
      return @access_token if @access_token && @token_expires_at.future?

      now = Time.current.to_i
      claims = { iss: credentials["client_email"], scope: SCOPE, aud: TOKEN_URL, iat: now, exp: now + 3600 }
      unsigned = [{ alg: "RS256", typ: "JWT" }, claims].map { |part| Base64.urlsafe_encode64(part.to_json, padding: false) }.join(".")
      signature = OpenSSL::PKey::RSA.new(credentials["private_key"]).sign("SHA256", unsigned)
      form = URI.encode_www_form(grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
                                 assertion: "#{unsigned}.#{Base64.urlsafe_encode64(signature, padding: false)}")
      status, reply = post(TOKEN_URL, form, "Content-Type" => "application/x-www-form-urlencoded")
      raise Retry, "Firebase sign-in failed (#{status})" unless status == 200

      @token_expires_at = Time.current + reply["expires_in"].to_i - 60
      @access_token = reply["access_token"]
    end

    def post(url, body, headers)
      status, text = (@transport || method(:net_http)).call(url, body, headers)
      [status, JSON.parse(text.presence || "{}")]
    rescue JSON::ParserError
      [status, {}]
    rescue *Upstream::NET_ERRORS => e
      raise Retry, "Could not reach Firebase (#{e.class})"
    end

    def net_http(url, body, headers)
      uri = URI(url)
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 10) do |http|
        response = http.post(uri.request_uri, body, headers)
        [response.code.to_i, response.body]
      end
    end
  end
end
