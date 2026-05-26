class CourseModule < ApplicationRecord
  self.table_name = "modules"

  belongs_to :course
  has_many :lessons, foreign_key: :module_id, inverse_of: :course_module, dependent: :destroy
  has_one  :quiz,    foreign_key: :module_id, inverse_of: :course_module, dependent: :destroy

  validates :name,      presence: true, length: { maximum: 50 }
  validates :order_num, presence: true, numericality: { only_integer: true }
end
