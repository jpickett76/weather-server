class Heartbeat < ApplicationRecord
  def self.beat(name, error: nil)
    now = Time.current
    row = { name:, last_run_at: now, last_error: error&.truncate(250) }
    row[:last_success_at] = now unless error
    upsert(row, unique_by: :name)
  end
end
