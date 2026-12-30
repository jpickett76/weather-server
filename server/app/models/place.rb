class Place < ApplicationRecord
  LIMIT_PER_DEVICE = 10
  LEVELS = %w[Minor Moderate Severe Extreme].freeze

  belongs_to :device
  has_many :alert_deliveries, dependent: :delete_all

  validates :name, presence: true, length: { maximum: 80 }
  validates :lat, numericality: { in: -90..90 }
  validates :lon, numericality: { in: -180..180 }
  validates :min_severity, inclusion: { in: LEVELS }
  validate :within_limit, on: :create

  scope :watched, -> { where(alerts_enabled: true).joins(:device).where.not(devices: { push_token: nil }) }

  def point = Point.new(lat, lon)

  def wants?(alert) = alert.level >= LEVELS.index(min_severity)

  private

  def within_limit
    errors.add(:base, "You can save up to #{LIMIT_PER_DEVICE} places") if device && device.places.count >= LIMIT_PER_DEVICE
  end
end
