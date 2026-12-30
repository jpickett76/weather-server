threads_count = Integer(ENV.fetch("RAILS_MAX_THREADS", 5))
threads threads_count, threads_count
port ENV.fetch("PORT", 3000)
environment ENV.fetch("RAILS_ENV", "development")

# Runs the alert checker alongside the web server, so one process does it all.
if ENV.fetch("RUN_JOBS_IN_PUMA", "true") == "true"
  plugin :solid_queue
  solid_queue_mode :async # same process, so it fits on small machines
end
plugin :tmp_restart
