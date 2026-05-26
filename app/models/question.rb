class Question < ApplicationRecord
  belongs_to :quiz, inverse_of: :questions
  has_many :alternatives, dependent: :destroy, inverse_of: :question

  validates :statement, presence: true
  validates :order_num, presence: true, numericality: { only_integer: true }
  validates :points,    numericality: { only_integer: true, greater_than: 0 }

  validate :rn02_alternatives_rule

  accepts_nested_attributes_for :alternatives

  private

  # RN02 / RF20: ≥ 2 alternatives, exatamente 1 correct.
  # Roda apenas quando há alternatives carregadas (criação aninhada ou após persist).
  def rn02_alternatives_rule
    alts = alternatives.reject(&:marked_for_destruction?)
    return if alts.empty? && persisted? # validação pós-criação fica a cargo do controller que adiciona

    if alts.size < 2
      errors.add(:alternatives, "pergunta precisa de no mínimo 2 alternativas")
    end
    correct_count = alts.count { |a| a.correct }
    if correct_count != 1
      errors.add(:alternatives, "pergunta precisa de exatamente 1 alternativa correta")
    end
  end
end
