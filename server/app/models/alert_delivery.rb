# One row per alert per saved place, so nobody gets the same alert twice.
class AlertDelivery < ApplicationRecord
  STATUSES = %w[pending sent quiet expired failed].freeze # "quiet" = a routine update we chose not to buzz for

  belongs_to :place

  validates :status, inclusion: { in: STATUSES }

  # Built only from the NWS alert ID and the place's position, never from this server's own row IDs,
  # so every server sends the same tag for the same alert and the phone shows it once.
  # 32 hex characters fits both limits: APNs collapse IDs (64 bytes) and web push Topics (32 characters).
  def push_tag = Digest::SHA256.hexdigest("#{alert_id}|#{place.point}").first(32)
end
