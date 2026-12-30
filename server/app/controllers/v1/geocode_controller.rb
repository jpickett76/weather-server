module V1
  # Find a place by name, for phones that can't or won't share their location.
  class GeocodeController < ApplicationController
    rate_limit to: 10, within: 1.minute, by: -> { current_device.id },
               with: -> { problem("Too many searches. Wait a minute and try again.", :too_many_requests) }

    def index = render(json: { results: Geocoder.search(params.require(:q)) })
  end
end
