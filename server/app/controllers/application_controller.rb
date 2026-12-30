class ApplicationController < ActionController::API
  before_action :authenticate

  rescue_from(ActiveRecord::RecordInvalid) { |e| problem(e.record.errors.full_messages.to_sentence, :unprocessable_content) }
  rescue_from(ActiveRecord::RecordNotFound) { problem("Not found", :not_found) }
  rescue_from(ActionController::ParameterMissing) { |e| problem(e.message, :bad_request) }
  rescue_from(Point::Invalid) { |e| problem(e.message, :bad_request) }
  rescue_from(Upstream::NotFound) { problem("The National Weather Service doesn't cover that location", :not_found) }
  rescue_from(Upstream::Unavailable) { |e| problem(e.message, :service_unavailable) }

  private

  attr_reader :current_device

  def authenticate
    @current_device = Device.authenticate(request.authorization.to_s[/\ABearer (\S+)\z/, 1])
    return problem("This phone isn't registered. Enter an invite code.", :unauthorized) unless @current_device

    @current_device.touch(:last_seen_at) if @current_device.last_seen_at.nil? || @current_device.last_seen_at < 1.hour.ago
  end

  def problem(message, status) = render(json: { error: message }, status:)

  def point = @point ||= Point.parse(params.require(:lat), params.require(:lon))
end
