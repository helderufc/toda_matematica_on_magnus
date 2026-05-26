class Quiz < ApplicationRecord
  belongs_to :course_module, foreign_key: :module_id, class_name: "CourseModule", inverse_of: :quiz
  has_many :questions, -> { order(:order_num) }, dependent: :destroy, inverse_of: :quiz

  validates :module_id, uniqueness: true # RN09

  accepts_nested_attributes_for :questions
end
