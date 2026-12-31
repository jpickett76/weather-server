require "net/http"

# Every call to a federal (or Iowa State) data service goes through here. Answers are kept in
# PostgreSQL, so many phones cost one request, and a short outage falls back to the last good copy.
class Upstream
  class Error < StandardError; end
  class Unavailable < Error; end
  class NotFound < Error; end

  Result = Data.define(:body, :fetched_at, :stale)
  Response = Data.define(:status, :body, :location)

  NET_ERRORS = [SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, EOFError, IOError,
                Net::ProtocolError, Net::HTTPBadResponse].freeze

  class << self
    attr_writer :transport # swapped out in tests

    # parse: turns the raw answer into JSON-friendly data. Defaults to reading JSON; give it a lambda for XML and the like.
    def get(url, ttl:, max_stale: 6.hours, headers: {}, parse: nil)
      cached = CachedResponse.find_by(url:)
      return result(cached, stale: false) if cached&.fresh?(ttl)

      begin
        body = fetch(url, headers:, parse:)
        CachedResponse.store(url, body)
        Result.new(body:, fetched_at: Time.current, stale: false)
      rescue Unavailable
        raise unless cached&.fresh?(max_stale)

        result(cached, stale: true)
      end
    end

    # Straight to the source, no cache and no database.
    def fetch(url, headers: {}, parse: nil)
      response = request(url, headers)
      if [301, 302, 307, 308].include?(response.status) && response.location
        target = URI.join(url, response.location)
        raise Unavailable, "#{host(url)} redirected to another site" unless target.host == host(url) && target.scheme == "https"

        response = request(target.to_s, headers)
      end

      case response.status
      when 200 then parse ? parse.call(response.body) : JSON.parse(response.body)
      when 400, 404 then raise NotFound, "#{host(url)} has nothing for that location"
      else raise Unavailable, "#{host(url)} answered #{response.status}"
      end
    rescue JSON::ParserError
      raise Unavailable, "#{host(url)} sent something unreadable"
    end

    def user_agent = "(#{ENV.fetch('APP_NAME', 'weather-server')}, #{ENV.fetch('CONTACT_EMAIL', 'no-contact-set')})"

    private

    def result(cached, stale:) = Result.new(body: cached.body, fetched_at: cached.fetched_at, stale:)
    def host(url) = URI(url).host

    def request(url, headers)
      transport.call(url, { "User-Agent" => user_agent, "Accept" => "application/geo+json, application/json" }.merge(headers))
    rescue *NET_ERRORS => e
      raise Unavailable, "Could not reach #{host(url)} (#{e.class})"
    end

    def transport = @transport || method(:net_http)

    def net_http(url, headers)
      uri = URI(url)
      Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 4, read_timeout: 8) do |http|
        response = http.get(uri.request_uri, headers)
        Response.new(status: response.code.to_i, body: response.body, location: response["location"])
      end
    end
  end
end
