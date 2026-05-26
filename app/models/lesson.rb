class Lesson < ApplicationRecord
  belongs_to :course_module, foreign_key: :module_id, class_name: "CourseModule", inverse_of: :lessons

  validates :name,      presence: true, length: { maximum: 255 }
  validates :order_num, presence: true, numericality: { only_integer: true }
  validates :file_type, inclusion: { in: %w[pdf], message: "deve ser pdf" }, allow_nil: true
end
