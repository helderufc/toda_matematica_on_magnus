module Api
  module V1
    class BaseController < ApplicationController
      include Paginated
      include Cacheable
    end
  end
end
