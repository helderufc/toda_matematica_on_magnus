# Puma config — equiparado ao benchmark Spring/FastAPI: 12 workers × 5 threads = 60 slots.

workers ENV.fetch("WEB_CONCURRENCY", 8).to_i
threads_count = ENV.fetch("RAILS_MAX_THREADS", 10).to_i
threads threads_count, threads_count

preload_app!

backlog = ENV.fetch("PUMA_BACKLOG", 16384).to_i
socket  = ENV["PUMA_SOCKET"].to_s.strip

if socket.empty?
  bind "tcp://0.0.0.0:#{ENV.fetch('PORT', 3000)}?backlog=#{backlog}"
else
  bind "unix://#{socket}?backlog=#{backlog}"
end

before_fork do
  ActiveRecord::Base.connection_pool.disconnect! if defined?(ActiveRecord)
end

on_worker_boot do
  ActiveRecord::Base.establish_connection if defined?(ActiveRecord)
end

plugin :tmp_restart

pidfile ENV["PIDFILE"] if ENV["PIDFILE"]
