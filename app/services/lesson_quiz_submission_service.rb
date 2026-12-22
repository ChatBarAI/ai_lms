class LessonQuizSubmissionService
  MAX_ANSWER_LENGTH = 10_000

  class AnswerTooLong < StandardError; end
  class MarkingPending < StandardError; end

  def initialize(lesson:, enrollment:, answers:)
    @lesson = lesson
    @enrollment = enrollment
    @answers = answers
  end

  def call
    raise AnswerTooLong if @answers.values.any? { |answer| answer.to_s.length > MAX_ANSWER_LENGTH }

    progress = @enrollment.progresses.find_or_create_by!(lesson_id: @lesson.id)
    progress.recover_overdue_scoring!
    progress.with_lock do
      raise MarkingPending if progress.quiz_attempts.ordered.last&.pending?

      @lesson.persist_submission_answers!(enrollment: @enrollment, answers: @answers)
      attempt = progress.quiz_attempts.create!(
        enrollment: @enrollment, lesson: @lesson, attempt_number: progress.next_attempt_number,
        status: :pending, submitted_at: Time.current
      )

      score = LessonProgressScoreService.call(progress, attempt: attempt)
      queued = score.nil? && queue_pending_answers(progress, attempt)
      { progress: progress, queued_ai_scoring: queued, manual_marking_pending: score.nil? && !queued, score: score }
    end
  end

  private

  def queue_pending_answers(progress, attempt)
    progress.update!(
      status: :in_progress, score: nil, scoring_error: nil,
      scoring_submitted_at: attempt.submitted_at, scoring_retry_count: 0
    )
    return false unless progress.pending_answers.where(manual_review: false).exists? && @lesson.ai_marking?

    LessonScoringJob.perform_later(progress.id, attempt.id)
    ScoringCleanupJob.set(wait: ScoringCleanupJob::RETRY_DELAY).perform_later(progress.id, attempt.id)
    true
  end
end
