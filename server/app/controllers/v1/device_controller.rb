module V1
  class DeviceController < ApplicationController
    rate_limit to: 5, within: 1.minute, only: :test_push, with: -> { problem("Wait a minute and try again", :too_many_requests) }

    def show = render(json: summary)

    def update
      current_device.claim_push_token!(params[:push_token]) if params.key?(:push_token)
      current_device.update!(name: params[:name]) if params.key?(:name)
      render json: summary
    end

    def destroy
      current_device.destroy!
      head :no_content
    end

    def test_push
      return problem("This server has no push keys set up", :unprocessable_content) unless Push.configured?
      return problem("Notifications are off on this phone", :unprocessable_content) unless current_device.push_token

      # delay: seconds to wait (up to 60), so the app can be closed first.
      delay = params[:delay].to_i.clamp(0, 60)
      if delay.positive?
        TestPushJob.set(wait: delay.seconds).perform_later(current_device)
        return head :accepted
      end

      Push.deliver(token: current_device.push_token, title: "Test alert", body: "Weather alerts are working on this phone.")
      head :no_content
    rescue Push::DeadToken
      current_device.update!(push_token: nil)
      problem("This phone needs to turn notifications on again", :unprocessable_content)
    rescue Push::Retry, Push::Rejected => e
      problem(e.message, :bad_gateway)
    end

    private

    # The invite's label and how full it is, so someone can tell whether there's room to share the code. Never the
    # other phones on it: a shared family code shouldn't show who else is using the server.
    def summary
      invite = current_device.invite
      { id: current_device.id, name: current_device.name, platform: current_device.platform, push_enabled: current_device.push_token.present?,
        invite: invite && { label: invite.label, used: invite.uses, max: invite.max_uses, expires_at: invite.expires_at } }
    end
  end
end
