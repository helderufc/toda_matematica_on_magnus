module Api::V1
  class QuizAIController < BaseController
    def gerar
      mod = CourseModule.find(params[:module_id])
      quantidade = (params[:quantidade].presence || 5).to_i.clamp(1, 50)
      payload = AI::QuizGenerator.call(mod, quantidade: quantidade)
      PendingStore.put(PendingStore.quiz_key(mod.id), payload)
      render json: payload.merge(module_id: mod.id, status: "pendente")
    end

    def pendente
      mod_id = params[:module_id].to_i
      data = PendingStore.get(PendingStore.quiz_key(mod_id))
      return render(json: { error: "Nenhum quiz pendente" }, status: :not_found) if data.nil?
      render json: data.merge("module_id" => mod_id)
    end

    def confirmar
      mod = CourseModule.find(params[:module_id])
      raise ActiveRecord::RecordNotUnique, "módulo já possui quiz" if Quiz.exists?(module_id: mod.id)
      data = PendingStore.get(PendingStore.quiz_key(mod.id))
      return render(json: { error: "Nenhum quiz pendente" }, status: :not_found) if data.nil?

      quiz = nil
      ActiveRecord::Base.transaction do
        quiz = mod.build_quiz(
          show_wrong_answers:   data["show_wrong_answers"],
          show_correct_answers: data["show_correct_answers"],
          show_points:          data["show_points"]
        )
        Array(data["questions"]).each do |q|
          question = quiz.questions.build(
            statement: q["statement"], points: q["points"], order_num: q["order_num"]
          )
          Array(q["alternatives"]).each do |a|
            question.alternatives.build(text: a["text"], correct: a["correct"])
          end
        end
        quiz.save!
      end
      PendingStore.del(PendingStore.quiz_key(mod.id))
      render json: Serializers.quiz(quiz), status: :created
    end

    def regerar
      mod = CourseModule.find(params[:module_id])
      quantidade = (params[:quantidade].presence || 5).to_i.clamp(1, 50)
      payload = AI::QuizGenerator.call(mod, quantidade: quantidade)
      PendingStore.put(PendingStore.quiz_key(mod.id), payload)
      render json: payload.merge(module_id: mod.id, status: "pendente")
    end
  end
end
