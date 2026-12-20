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

  def pending_answers
    QuestionAnswer.free_text.pending.where(enrollment_id: enrollment_id, questions: { lesson_id: lesson_id })
  end

  # Call under the progress lock. A retry must never grade a later submission.
  def current_scoring_attempt?(attempt_id)
    latest = quiz_attempts.ordered.last
    return latest.nil? if attempt_id.nil?

    latest&.pending? && latest.id == attempt_id
  end

  # Call under the progress lock. Answers the AI could not score go to a human
  # marker; they are never failed automatically.
  def hand_pending_answers_to_marker!
    pending_answers.where(manual_review: false).update_all(manual_review: true, updated_at: Time.current)
    update!(scoring_error: nil)
  end

  # Settles every progress in these lessons whose latest attempt is overdue.
  def self.recover_overdue_scoring!(lesson_ids)
    where(lesson_id: lesson_ids)
      .where(id: QuizAttempt.pending.where(submitted_at: ...ScoringCleanupJob::OVERDUE_AFTER.ago).select(:progress_id))
      .find_each(&:recover_overdue_scoring!)
  end

  # ScoringCleanupJob settles an attempt within OVERDUE_AFTER. If that job was
  # lost or failed, the attempt would stay pending: the student could not
  # resubmit and no marker could score the answers. Settle it here instead.
  # Returns true when it changed anything.
  def recover_overdue_scoring!
    return false unless overdue_scoring_attempt?(quiz_attempts.ordered.last)

    recovered = with_lock do
      next false unless overdue_scoring_attempt?(quiz_attempts.ordered.last)

      if pending_answers.where(manual_review: false).exists?
        hand_pending_answers_to_marker!
        true
      elsif pending_answers.none?
        # A worker stopped after saving the last score but before finalizing.
        LessonProgressScoreService.call(self)
        true
      else
        false # Already waiting for a human marker.
      end
    end
    ActionCable.server.broadcast("scoring:#{id}", { event: "scoring_complete" }) if recovered
    recovered
  end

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

  def overdue_scoring_attempt?(attempt)
    attempt&.pending? && attempt.submitted_at < ScoringCleanupJob::OVERDUE_AFTER.ago
  end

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
