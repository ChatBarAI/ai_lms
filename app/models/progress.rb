class Progress < ApplicationRecord
  self.table_name = "progresses"

  belongs_to :enrollment
  belongs_to :lesson
  has_many :quiz_attempts, dependent: :destroy

  enum :status, { not_started: 0, in_progress: 1, completed: 2 }, default: :not_started

  validates :enrollment_id, uniqueness: { scope: :lesson_id }
  validates :score, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }, allow_nil: true

  scope :completed_between, ->(range) { range ? where(completed_at: range) : all }
  scope :with_score, -> { where.not(score: nil) }

  before_save :stamp_completed_at
  after_save :record_enrollment_completion, if: -> { saved_change_to_status? && completed? }

  def next_attempt_number
    quiz_attempts.maximum(:attempt_number).to_i + 1
  end

  # Progress measures completion; score remains the unmodified quiz mark.
  def completion_percentage
    return 100.0 if completed?

    material_fraction = materials_completion_fraction
    return (material_fraction * 100).round(1) if lesson.questions.empty?

    material_weight = completion_materials.empty? ? 0 : 20
    percentage = material_fraction * material_weight + score.to_f * (100 - material_weight) / 100
    [ percentage.round(1), 99.0 ].min
  end

  def refresh_material_progress!
    return if completed?
    return if materials_completion_fraction.zero?

    self.status = if lesson.questions.empty?
      materials_completion_fraction == 1.0 ? :completed : :in_progress
    else
      score.present? ? status_for_score(score) : :in_progress
    end
    save! if changed?
  end

  # A passing quiz completes the lesson only once its required materials are done too.
  def status_for_score(score)
    score >= lesson.effective_pass_mark && lesson.lesson_materials_complete_for?(enrollment) ? :completed : :in_progress
  end

  private

  def record_enrollment_completion
    enrollment.record_completion!
  end

  def completion_materials
    lesson.lesson_materials.to_a
  end

  # Required materials set the bar. Optional materials count when the lesson has no
  # required ones, and otherwise only once this learner has read them, so a material
  # made required later lowers progress in proportion instead of discarding the
  # optional reading already done. All required materials read still means 1.0.
  def materials_completion_fraction
    materials = completion_materials
    return 0.0 if materials.empty?

    acknowledged_ids = enrollment.lesson_material_acknowledgements
      .where(lesson_material_id: materials.map(&:id))
      .pluck(:lesson_material_id)
      .to_set
    required, optional = materials.partition(&:required?)
    counted = required.empty? ? optional : required + optional.select { |material| acknowledged_ids.include?(material.id) }

    counted.count { |material| acknowledged_ids.include?(material.id) }.to_f / counted.size
  end

  def stamp_completed_at
    if status_changed? && completed? && completed_at.blank?
      self.completed_at = Time.current
    end
  end
end
