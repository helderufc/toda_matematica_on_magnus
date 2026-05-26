class Course < ApplicationRecord
  has_many :modules, class_name: "CourseModule", dependent: :destroy

  validates :title,       presence: true, length: { maximum: 255 }
  validates :category,    presence: true, length: { maximum: 100 }
  validates :description, presence: true
end
