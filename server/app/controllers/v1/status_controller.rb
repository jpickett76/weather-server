module V1
  # Public. The app calls this to confirm a server address and to warn people if alerts have stopped.
  class StatusController < ApplicationController
    skip_before_action :authenticate

    def show
      heartbeat = Heartbeat.find_by(name: "alerts")
      last = heartbeat&.last_success_at
      render json: {
        name: ENV.fetch("SERVER_NAME", "Weather Server"), version: WeatherServer::VERSION, api: 1,
        push_enabled: Push.configured?, web_push: ENV["FIREBASE_WEB_CONFIG"].present? && ENV["FIREBASE_VAPID_KEY"].present?, alerts_ok: Push.configured? && last.present? && last > 5.minutes.ago,
        alerts_last_checked_at: last, time: Time.current
      }
    end
  end
end
