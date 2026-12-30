module V1
  class PlacesController < ApplicationController
    def index = render(json: current_device.places.order(:id).map { summary(_1) })

    def create
      Nws.location(point) # make sure NWS covers it before promising alerts for it
      place = current_device.places.create!(settings.merge(lat: point.lat, lon: point.lon))
      render json: summary(place), status: :created
    end

    def update
      place = current_device.places.find(params[:id])
      place.update!(settings)
      render json: summary(place)
    end

    def destroy
      current_device.places.find(params[:id]).destroy!
      head :no_content
    end

    private

    def settings = params.permit(:name, :alerts_enabled, :min_severity)

    def summary(place)
      { id: place.id, name: place.name, lat: place.lat.to_f, lon: place.lon.to_f, alerts_enabled: place.alerts_enabled,
        min_severity: place.min_severity, alerts_checked_at: place.alerts_checked_at }
    end
  end
end
