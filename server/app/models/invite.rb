class Invite < ApplicationRecord
  ALPHABET = %w[A B C D E F G H J K M N P Q R S T U V W X Y Z 2 3 4 5 6 7 8 9].freeze # no 0/O or 1/I/L

  has_many :devices

  before_validation { self.code ||= self.class.new_code }
  validates :max_uses, numericality: { greater_than: 0 }

  def self.new_code = Array.new(3) { Array.new(4) { ALPHABET.sample(random: SecureRandom) }.join }.join("-")

  def self.normalize(code) = code.to_s.upcase.gsub(/[^A-Z0-9]/, "").scan(/.{1,4}/).join("-")

  # Uses up one slot and registers the phone. Returns [device, token], or nil if the code is no good.
  def self.redeem(code, **device_attributes)
    transaction do
      invite = lock.find_by(code: normalize(code))
      next unless invite&.usable?

      device, token = Device.register(invite:, **device_attributes)
      invite.increment!(:uses)
      [device, token]
    end
  end

  def usable? = uses < max_uses && (expires_at.nil? || expires_at.future?)
end
