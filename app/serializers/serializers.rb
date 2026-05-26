module Serializers
  module_function

  def course(c)
    { id: c.id, title: c.title, category: c.category, description: c.description,
      image_path: c.image_path, created_at: c.created_at, updated_at: c.updated_at }
  end

  def course_module(m)
    { id: m.id, name: m.name, order_num: m.order_num, image_path: m.image_path,
      course_id: m.course_id, created_at: m.created_at, updated_at: m.updated_at }
  end

  def lesson(l)
    { id: l.id, name: l.name, order_num: l.order_num, file_path: l.file_path, file_type: l.file_type,
      content_editor: l.content_editor, content_generated: l.content_generated,
      module_id: l.module_id, created_at: l.created_at, updated_at: l.updated_at }
  end

  def quiz(q)
    questions = q.questions.loaded? ? q.questions.sort_by(&:order_num) : q.questions.includes(:alternatives)
    { id: q.id, module_id: q.module_id,
      show_wrong_answers: q.show_wrong_answers, show_correct_answers: q.show_correct_answers,
      show_points: q.show_points,
      questions: questions.map { |qq| question(qq) },
      created_at: q.created_at, updated_at: q.updated_at }
  end

  def question(q)
    { id: q.id, statement: q.statement, points: q.points, order_num: q.order_num, quiz_id: q.quiz_id,
      alternatives: q.alternatives.map { |a| alternative(a) } }
  end

  def alternative(a)
    { id: a.id, text: a.text, correct: a.correct, question_id: a.question_id }
  end
end
