Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  config.consider_all_requests_local = true
  config.action_dispatch.show_exceptions = :rescuable
  config.active_job.queue_adapter = :test
  config.active_support.deprecation = :stderr
  config.cache_store = :memory_store
end
