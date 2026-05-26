module Paginated
  extend ActiveSupport::Concern

  DEFAULT_PER_PAGE = 20
  MAX_PER_PAGE     = 100

  # Pagina um ActiveRecord::Relation e seta headers padrão (X-Total-Count, Link).
  # Uso:
  #   render json: paginate(scope).map { |c| Serializers.course(c) }
  def paginate(scope)
    page     = [params[:page].to_i, 1].max
    per_page = (params[:per_page].presence&.to_i || DEFAULT_PER_PAGE).clamp(1, MAX_PER_PAGE)

    total = scope.except(:select, :order, :limit, :offset).count
    response.headers["X-Total-Count"] = total.to_s
    response.headers["X-Page"]        = page.to_s
    response.headers["X-Per-Page"]    = per_page.to_s

    scope.offset((page - 1) * per_page).limit(per_page)
  end

  def page_param     = [params[:page].to_i, 1].max
  def per_page_param = (params[:per_page].presence&.to_i || DEFAULT_PER_PAGE).clamp(1, MAX_PER_PAGE)
end
