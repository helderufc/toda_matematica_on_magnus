class PendingStore
  TTL_SECONDS = (ENV.fetch("PENDING_TTL_SECONDS", 1800)).to_i

  class << self
    def lesson_key(id) = "pending:lesson:#{id}"
    def quiz_key(module_id) = "pending:module:#{module_id}:quiz"

    def put(key, value)
      REDIS.with { |c| c.call("SET", key, Oj.dump(value, mode: :compat), "EX", TTL_SECONDS) }
    end

    def get(key)
      raw = REDIS.with { |c| c.call("GET", key) }
      raw && Oj.load(raw, mode: :compat)
    end

    def del(key)
      REDIS.with { |c| c.call("DEL", key) }
    end
  end
end
