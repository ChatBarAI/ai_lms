class LessonProgressScoreService
  def self.call(progress, attempt: nil)
    new(progress, attempt: attempt).call
  end

  def initialize(progress, attempt: nil)
    @progress = progress
    @attempt = attempt
    @enrollment = progress.enrollment
    @lesson = progress.lesson
  end

  def call
    return nil if @progress.pending_answers.exists?

    @progress.scoring_error = nil

    score = calculate_score
    @progress.score = score
    @progress.status = @progress.status_for_score(score)
    @progress.save!
    finalize_attempt(score)
    score
  end

  private

  def calculate_score
    questions = @lesson.questions.to_a
    return 0.0 if questions.empty?

    answers_by_question = QuestionAnswer
      .where(enrollment_id: @enrollment.id, question_id: questions.map(&:id))
      .index_by(&:question_id)

    total_points = 0.0
    earned_points = 0.0

    questions.each do |question|
      weight = question.weight
      total_points += weight

      answer = answers_by_question[question.id]
      next unless answer

      if question.free_text?
        earned_points += (answer.ai_score / 10.0) * weight
      else
        earned_points += weight if question.answer_correct?(answer.answer_text)
      end
    end

    total_points.positive? ? ((earned_points / total_points) * 100).round(1) : 0.0
  end

  def finalize_attempt(score)
    attempt = @attempt || @progress.quiz_attempts.pending.order(created_at: :desc).first
    return unless attempt

    attempt.update!(status: :scored, score: score, completed_at: Time.current)
  end
end
