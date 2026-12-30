module V1
  class DevicesController < ApplicationController
    skip_before_action :authenticate
    rate_limit to: 10, within: 5.minutes, with: -> { problem("Too many tries. Wait a few minutes.", :too_many_requests) }

    def create
      device, token = Invite.redeem(params.require(:invite_code), platform: params.require(:platform), name: params[:name])
      return problem("That invite code isn't valid or has been used up", :forbidden) unless device

      render json: { device_id: device.id, token: }, status: :created
    end
  end
end
