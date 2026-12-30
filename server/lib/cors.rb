# Lets the web version of the app call this server from another address.
# Safe with "*" because requests are authorised by a bearer token, never cookies.
class Cors
  HEADERS = {
    "access-control-allow-origin" => "*",
    "access-control-allow-methods" => "GET, POST, PATCH, DELETE, OPTIONS",
    "access-control-allow-headers" => "Authorization, Content-Type",
    "access-control-max-age" => "86400"
  }.freeze

  def initialize(app) = @app = app

  def call(env)
    return @app.call(env) unless env["PATH_INFO"].start_with?("/v1/")
    return [204, HEADERS.dup, []] if env["REQUEST_METHOD"] == "OPTIONS"

    status, headers, body = @app.call(env)
    [status, headers.merge(HEADERS), body]
  end
end
