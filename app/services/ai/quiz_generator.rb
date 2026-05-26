module AI
  class QuizGenerator
    NoReadableContent = Class.new(StandardError)

    def self.call(course_module, quantidade: 5)
      lessons = course_module.lessons.where.not(content_editor: [nil, ""]).pluck(:name, :content_editor)
      raise NoReadableContent, "módulo sem conteúdo legível nas aulas" if lessons.empty?

      questions = Array.new(quantidade) do |i|
        seed = lessons[i % lessons.size]
        snippet = seed[1].to_s.strip[0, 80]
        {
          statement: "Sobre '#{seed[0]}', qual afirmação é correta? (##{i + 1})",
          points: 1,
          order_num: i + 1,
          alternatives: [
            { text: "Resposta correta — #{snippet}", correct: true  },
            { text: "Distrator A",                   correct: false },
            { text: "Distrator B",                   correct: false },
            { text: "Distrator C",                   correct: false }
          ]
        }
      end

      { show_wrong_answers: false, show_correct_answers: false, show_points: false, questions: questions }
    end
  end
end
