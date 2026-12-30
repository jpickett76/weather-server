module V1
  class RadarController < ApplicationController
    def show = render(json: RadarFrames.new.as_json)
  end
end
