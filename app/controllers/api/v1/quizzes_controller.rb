module Api::V1
  class QuizzesController < BaseController
    # POST /modules/:module_id/quiz  — RN11: criação manual já com perguntas e alternativas
    def create
      mod = CourseModule.find(params[:module_id])
      raise ActiveRecord::RecordNotUnique, "módulo já possui quiz" if Quiz.exists?(module_id: mod.id) # RN09

      quiz = mod.build_quiz(quiz_params)
      Array(params[:questions]).each_with_index do |q, idx|
        question = quiz.questions.build(
          statement: q[:statement],
          points:    q[:points].presence || 1,
          order_num: q[:order_num].presence || idx + 1
        )
        Array(q[:alternatives]).each do |a|
          question.alternatives.build(text: a[:text], correct: ActiveModel::Type::Boolean.new.cast(a[:correct]))
        end
      end
      raise ActiveRecord::RecordInvalid.new(quiz), quiz.errors.full_messages.join(", ") if quiz.questions.empty? # RN11

      quiz.save!
      render json: Serializers.quiz(quiz), status: :created
    end

    # GET /modules/:module_id/quiz
    def show
      mod = CourseModule.find(params[:module_id])
      quiz = mod.quiz or return render(json: { error: "Quiz não encontrado" }, status: :not_found)
      render json: Serializers.quiz(quiz)
    end

    # POST /quiz/:id — configurar exibição
    def configurar
      quiz = Quiz.find(params[:id])
      quiz.update!(params.permit(:show_wrong_answers, :show_correct_answers, :show_points))
      render json: Serializers.quiz(quiz)
    end

    private

    def quiz_params
      params.permit(:show_wrong_answers, :show_correct_answers, :show_points)
    end
  end
end
