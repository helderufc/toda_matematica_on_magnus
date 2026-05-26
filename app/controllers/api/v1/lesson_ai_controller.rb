module Api::V1
  class LessonAIController < BaseController
    def gerar
      lesson = Lesson.find(params[:lesson_id])
      content = AI::ContentGenerator.call(lesson)
      PendingStore.put(PendingStore.lesson_key(lesson.id), { content: content })
      render json: { lesson_id: lesson.id, content: content, status: "pendente" }
    end

    def pendente
      lesson_id = params[:lesson_id].to_i
      data = PendingStore.get(PendingStore.lesson_key(lesson_id))
      return render(json: { error: "Nenhum conteúdo pendente" }, status: :not_found) if data.nil?
      render json: { lesson_id: lesson_id, content: data["content"] }
    end

    def confirmar
      lesson = Lesson.find(params[:lesson_id])
      data = PendingStore.get(PendingStore.lesson_key(lesson.id))
      return render(json: { error: "Nenhum conteúdo pendente" }, status: :not_found) if data.nil?
      lesson.update!(content_editor: data["content"], content_generated: data["content"])
      PendingStore.del(PendingStore.lesson_key(lesson.id))
      render json: Serializers.lesson(lesson)
    end

    def regerar
      lesson = Lesson.find(params[:lesson_id])
      content = AI::ContentGenerator.call(lesson)
      PendingStore.put(PendingStore.lesson_key(lesson.id), { content: content })
      render json: { lesson_id: lesson.id, content: content, status: "pendente" }
    end
  end
end
