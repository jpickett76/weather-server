module V1
  class AlertsController < ApplicationController
    def index
      result = Nws.alerts(point)
      render json: { alerts: Nws.parse_alerts(result.body).sort_by { -_1.rank }.as_json, checked_at: result.fetched_at, stale: result.stale }
    end
  end
end
