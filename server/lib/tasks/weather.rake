namespace :invites do
  desc "Make an invite code: bin/rails 'invites:create[Family,5]'"
  task :create, %i[label uses] => :environment do |_, args|
    invite = Invite.create!(label: args[:label], max_uses: (args[:uses] || 1).to_i)
    puts "#{invite.code}  (good for #{invite.max_uses} phone#{'s' if invite.max_uses > 1})"
  end

  desc "List invite codes and who has used them"
  task list: :environment do
    Invite.order(:id).each { |i| puts "#{i.code}  #{i.uses}/#{i.max_uses} used  #{i.label}" }
  end
end

namespace :devices do
  desc "List registered phones"
  task list: :environment do
    Device.includes(:invite).order(:id).each do |d|
      puts "#{d.id}  #{d.platform}  #{d.name || '-'}  invite: #{d.invite&.label || '-'}  last seen: #{d.last_seen_at&.to_date}  push: #{d.push_token ? 'on' : 'off'}"
    end
  end

  desc "Remove a phone: bin/rails 'devices:remove[3]'"
  task :remove, [:id] => :environment do |_, args|
    Device.find(args[:id]).destroy!
    puts "Removed."
  end
end

desc "Check that every data source answers from this machine: bin/rails 'check[40.71,-74.01]'"
task :check, %i[lat lon] => :environment do |_, args|
  point = Point.parse(args[:lat] || 39.7456, args[:lon] || -97.0892)
  ok = true
  report = ->(name, &block) do
    puts "OK    #{name}: #{block.call}"
  rescue StandardError => e
    ok = false
    puts "FAIL  #{name}: #{e.message}"
  end

  weather = nil
  report.("Location") { weather = WeatherReport.new(point).as_json; weather["place"].values_at("city", "state").join(", ") }
  if weather
    { "Alerts" => "alerts", "Current conditions" => "current", "Hourly" => "hourly", "Daily" => "daily", "Rain and snow totals" => "amounts" }.each do |name, key|
      report.(name) { value = weather[key] or raise(weather.dig("errors", key)); value.is_a?(Array) ? "#{value.size} entries" : "received" }
    end
  end
  report.("Future radar") { r = RadarFrames.new.as_json; raise r["future_error"] if r["future_error"]; "#{r['future'].size} frames" }
  report.("River gauges") { "#{RiverGauges.new(point).as_json.size} nearby" }
  puts "Push alerts: #{Push.configured? ? 'keys found' : 'not set up yet'}"
  exit 1 unless ok
end
