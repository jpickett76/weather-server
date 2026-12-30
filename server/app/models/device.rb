class Device < ApplicationRecord
  PLATFORMS = %w[android ios web].freeze

  belongs_to :invite, optional: true
  has_many :places, dependent: :destroy

  validates :platform, inclusion: { in: PLATFORMS }
  validates :name, length: { maximum: 80 }
  validates :push_token, length: { maximum: 4096 }

  normalizes :push_token, with: ->(token) { token.strip.presence }

  # The token is shown once. Only its hash is stored, so a leaked database can't be used to sign in.
  def self.register(**attributes)
    token = SecureRandom.urlsafe_base64(32)
    [create!(token_digest: digest(token), last_seen_at: Time.current, **attributes), token]
  end

  def self.authenticate(token)
    find_by(token_digest: digest(token)) if token.present?
  end

  def self.digest(token) = Digest::SHA256.hexdigest(token)

  # A reinstalled app can get the same push token back, so move it off the old record first.
  def claim_push_token!(token)
    transaction do
      token = token.to_s.strip.presence
      Device.where(push_token: token).where.not(id:).update_all(push_token: nil) if token
      update!(push_token: token)
    end
  end
end
