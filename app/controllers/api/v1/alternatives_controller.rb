module Api::V1
  class AlternativesController < BaseController
    def index
      question = Question.find(params[:question_id])
      render json: paginate(question.alternatives.order(:id)).map { |a| Serializers.alternative(a) }
    end

    def create
      question = Question.find(params[:question_id])
      alt = question.alternatives.create!(
        text: params[:text],
        correct: ActiveModel::Type::Boolean.new.cast(params[:correct])
      )
      render json: Serializers.alternative(alt), status: :created
    end
  end
end
