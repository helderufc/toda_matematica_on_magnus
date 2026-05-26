return if Rails.env.test? || ENV["DISABLE_RACK_ATTACK"]

# Contadores compartilhados entre os 4 workers Puma — sem Redis, cada worker
# teria seu próprio contador e o throttle anunciado viraria 4× efetivo.
Rack::Attack.cache.store = ActiveSupport::Cache::RedisCacheStore.new(
  url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0"),
  namespace: "rack-attack"
)

class Rack::Attack
  throttle("api/ip", limit: 300, period: 1.minute) do |req|
    req.ip if req.path.start_with?("/")
  end

  throttle("ai/ip", limit: 30, period: 1.minute) do |req|
    req.ip if req.path.include?("gerar") || req.path.include?("regerar")
  end
end

Rails.application.config.middleware.use Rack::Attack
