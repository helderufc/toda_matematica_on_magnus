ENV["RAILS_ENV"] ||= "test"
ENV["REDIS_URL"] ||= "redis://localhost:6379/15"
ENV["DATABASE_USER"] ||= "postgres"
ENV["UPLOAD_DIR"] ||= File.expand_path("../tmp/test_uploads", __dir__)

require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    self.use_transactional_tests = true

    setup do
      REDIS.with { |c| c.call("FLUSHDB") }
      FileUtils.rm_rf(ENV["UPLOAD_DIR"])
      FileUtils.mkdir_p(ENV["UPLOAD_DIR"])
    end
  end
end
