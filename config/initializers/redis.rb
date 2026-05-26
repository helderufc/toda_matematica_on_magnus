require "redis-client"
require "connection_pool"

REDIS = ConnectionPool.new(size: ENV.fetch("REDIS_POOL", 50).to_i, timeout: 1) do
  RedisClient.config(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0")).new_client
end
