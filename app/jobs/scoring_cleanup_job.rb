class ScoringCleanupJob < ApplicationJob
  queue_as :default

  MAX_RETRIES = 2
  RETRY_DELAY = 10.minutes
  STUCK_AFTER = 8.minutes
  # The last cleanup runs RETRY_DELAY after the last retry. Past this, with a
  # margin for a busy queue, the attempt is treated as stuck: see
  # Progress#recover_overdue_scoring!.
  OVERDUE_AFTER = RETRY_DELAY * (MAX_RETRIES + 1) + 15.minutes

  def perform(progress_id, quiz_attempt_id = nil)
    progress = Progress.find_by(id: progress_id)
    return unless progress

    notify = progress.with_lock do
      return unless progress.current_scoring_attempt?(quiz_attempt_id)
      return if progress.scoring_submitted_at && progress.scoring_submitted_at > STUCK_AFTER.ago

      pending = progress.pending_answers.where(manual_review: false)
      if pending.none?
        # Recover if a worker stopped between saving the last answer and finalizing.
        quiz_attempt_id && LessonProgressScoreService.call(progress)
      elsif progress.lesson.manual_marking? || progress.scoring_retry_count >= MAX_RETRIES
        progress.hand_pending_answers_to_marker!
      else
        progress.update!(scoring_retry_count: progress.scoring_retry_count + 1, scoring_submitted_at: Time.current)
        LessonScoringJob.perform_later(progress.id, quiz_attempt_id)
        ScoringCleanupJob.set(wait: RETRY_DELAY).perform_later(progress.id, quiz_attempt_id)
        false
      end
    end
    ActionCable.server.broadcast("scoring:#{progress.id}", { event: "scoring_complete" }) if notify
  end
end
