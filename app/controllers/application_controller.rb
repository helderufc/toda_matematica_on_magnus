class ApplicationController < ActionController::API
  rescue_from ActiveRecord::RecordNotFound,       with: :render_not_found
  rescue_from ActiveRecord::RecordInvalid,        with: :render_unprocessable
  rescue_from ActiveRecord::RecordNotUnique,      with: ->(e) { render_unprocessable_msg(e.message) }
  rescue_from Uploads::LocalStorage::InvalidType, with: :render_unsupported_media
  rescue_from AI::ContentGenerator::EmptySource,  with: ->(e) { render_unprocessable_msg(e.message) }
  rescue_from AI::QuizGenerator::NoReadableContent, with: ->(e) { render_unprocessable_msg(e.message) }

  private

  def render_not_found(error = nil)
    render json: { error: error&.message || "Recurso não encontrado" }, status: :not_found
  end

  def render_unprocessable(error)
    render json: { errors: error.record.errors.full_messages }, status: :unprocessable_entity
  end

  def render_unprocessable_msg(message)
    render json: { errors: [message] }, status: :unprocessable_entity
  end

  def render_unsupported_media(error)
    render json: { error: error.message }, status: :unsupported_media_type
  end
end
