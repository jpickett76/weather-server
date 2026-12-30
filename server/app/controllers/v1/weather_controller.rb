module V1
  class WeatherController < ApplicationController
    def show = render(json: WeatherReport.new(point).as_json)
  end
end
