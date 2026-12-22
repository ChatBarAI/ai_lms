class LessonScoringJob < ApplicationJob
  queue_as :default

  def perform(progress_id, quiz_attempt_id = nil)
    progress = Progress.find_by(id: progress_id)
    return unless progress

    scorer = FreeTextAnswerScorer.new(lesson: progress.lesson)
    return if scorer.policy.manual_marking? && quiz_attempt_id.nil?

    answers = progress.with_lock do
      return unless progress.current_scoring_attempt?(quiz_attempt_id)

      progress.pending_answers.where(manual_review: false).preload(:question).order(:id).to_a
    end

    retry_count = progress.scoring_retry_count
    last_error = nil
    scored = false
    answers.each do |answer|
      # Never hold a database lock during a provider request. Recheck the attempt
      # and the answer after the call in case a retry or a human got there first.
      attributes = score_attributes(scorer, answer)
      progress.with_lock do
        return unless progress.scoring_retry_count == retry_count && progress.current_scoring_attempt?(quiz_attempt_id)
        next unless progress.pending_answers.where(manual_review: false, id: answer.id).exists?

        answer.update!(attributes)
        last_error = attributes[:scoring_error] if attributes[:scoring_error]
        scored ||= attributes[:ai_score].present? || attributes[:ai_confidence].present?
      end
    end

    progress.with_lock do
      return unless progress.current_scoring_attempt?(quiz_attempt_id)

      error = progress.pending_answers.where(manual_review: false).where.not(scoring_error: nil).pick(:scoring_error)
      progress.update!(scoring_error: error) if progress.scoring_error != error
      LessonProgressScoreService.call(progress, attempt: progress.quiz_attempts.ordered.last)
      if last_error
        scorer.configuration&.record_error!(last_error)
      elsif scored
        scorer.configuration&.clear_error!
      end
    end
    ActionCable.server.broadcast("scoring:#{progress.id}", { event: "scoring_complete" })
  end

  private

  def score_attributes(scorer, answer)
    return { manual_review: true, scoring_error: nil } if scorer.policy.requires_manual_review?(answer.question)

    result = scorer.score_answer(
      question: answer.question.prompt,
      student_answer: answer.answer_text.to_s,
      expected_answer: answer.question.correct_answer.to_s
    )
    if scorer.policy.review_confidence?(result.confidence)
      { manual_review: true, ai_confidence: result.confidence, scoring_error: nil }
    else
      { ai_score: result.score, ai_confidence: result.confidence, scoring_error: nil, scored_at: Time.current }
    end
  rescue CbaiClient::Error, AiProviderClient::Error => error
    message = AiProviderClient.safe_error(error)
    Rails.logger.error "[LessonScoringJob] Failed to score answer #{answer.id}: #{message}"
    { scoring_error: message }
  end
end
