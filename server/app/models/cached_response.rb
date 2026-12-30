class CachedResponse < ApplicationRecord
  def self.store(url, body)
    upsert({ url:, body:, fetched_at: Time.current }, unique_by: :url)
  end

  def fresh?(ttl) = fetched_at > ttl.ago
end
