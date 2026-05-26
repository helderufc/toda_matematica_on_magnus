module Api::V1
  class QuestionsController < BaseController
    def index
      quiz = Quiz.find(params[:quiz_id])
      questions = paginate(quiz.questions.order(:order_num, :id).includes(:alternatives))
      render json: questions.map { |q| Serializers.question(q) }
    end

    # RF18 / RN02: adicionar pergunta com mín 2 alternativas e 1 correta
    def create
      quiz = Quiz.find(params[:quiz_id])
      question = quiz.questions.build(
        statement: params[:statement],
        points:    params[:points].presence || 1,
        order_num: params[:order_num].presence || (quiz.questions.maximum(:order_num).to_i + 1)
      )
      Array(params[:alternatives]).each do |a|
        question.alternatives.build(text: a[:text], correct: ActiveModel::Type::Boolean.new.cast(a[:correct]))
      end
      question.save!
      render json: Serializers.question(question), status: :created
    end
  end
end
