RubyVM::YJIT.enable if defined?(RubyVM::YJIT) && !Rails.env.test?
