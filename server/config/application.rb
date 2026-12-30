require_relative "boot"

require "rails"
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "action_controller/railtie"
require "rails/test_unit/railtie" unless ENV["RAILS_ENV"] == "production"

Bundler.require(*Rails.groups)

require_relative "../lib/cors"

module WeatherServer
  VERSION = "0.1.0"

  class Application < Rails::Application
    config.load_defaults 8.1
    config.api_only = true
    config.time_zone = "UTC"
    config.active_job.queue_adapter = :solid_queue
    config.filter_parameters += %i[token invite_code push_token lat lon]
    config.middleware.insert_before 0, Cors
  end
end
