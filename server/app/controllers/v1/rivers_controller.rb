module V1
  class RiversController < ApplicationController
    def index = render(json: { gauges: RiverGauges.new(point).as_json })
  end
end
