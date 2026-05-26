class Alternative < ApplicationRecord
  belongs_to :question, inverse_of: :alternatives

  validates :text, presence: true
end
