class CleanUpJob < ApplicationJob
  def perform
    CachedResponse.where(fetched_at: ...60.days.ago).delete_all
    CachedResponse.where("url LIKE ?", "%/alerts/active%").where(fetched_at: ...1.day.ago).delete_all
    AlertDelivery.where(created_at: ...30.days.ago).delete_all
    SolidQueue::Job.clear_finished_in_batches
  end
end
