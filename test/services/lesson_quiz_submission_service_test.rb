require "test_helper"

class LessonQuizSubmissionServiceTest < ActiveJob::TestCase
  setup do
    @lesson = lessons(:intro)
    @enrollment = enrollments(:student_in_algebra)
    @progress = progresses(:student_intro)
    @question = questions(:intro_q1)
    @question.update!(kind: :free_text)
    @model = AiModelConfiguration.create!(
      name: "Jev", provider: "typesafe_jev", api_key: "test-key", enabled_for_marking: true,
      base_url: "https://api.typesafe.ai/v1", model: "jev-latest"
    )
    @lesson.update!(free_text_marking_mode: "ai_model", marking_ai_model_configuration: @model)
  end

  test "rejects oversized submissions before writing answers or queuing work" do
    assert_no_enqueued_jobs do
      assert_raises(LessonQuizSubmissionService::AnswerTooLong) do
        submit("x" * (LessonQuizSubmissionService::MAX_ANSWER_LENGTH + 1))
      end
    end
    assert_empty @progress.quiz_attempts
    assert_empty @progress.pending_answers
  end

  test "does not replace answers or enqueue work while an attempt is pending" do
    submit("Original")
    assert_no_enqueued_jobs do
      assert_raises(LessonQuizSubmissionService::MarkingPending) { submit("Replacement") }
    end
    assert_equal "Original", @progress.pending_answers.sole.answer_text
    assert_equal 1, @progress.quiz_attempts.count
  end

  test "missing reference answer is marked manually while another answer is scored by AI" do
    @question.update!(correct_answer: " ")
    questions(:intro_q2).update!(kind: :free_text)
    assert submit("Two")[:queued_ai_scoring]
    attempt = @progress.quiz_attempts.sole
    score_attempt(attempt, confidence: 0.9, expected_answer: "4")

    answer = @progress.pending_answers.sole
    assert_equal @question, answer.question
    assert answer.manual_review?
    assert_includes QuestionAnswer.awaiting_human, answer
    assert_nil @progress.reload.score
    assert attempt.reload.pending?

    ManualAnswerScorer.call(answer, 8)
    assert_equal 90, @progress.reload.score
    assert attempt.reload.scored?
  end

  test "low confidence results go to a human when a threshold is set" do
    @model.update!(minimum_marking_confidence: 0.8)
    submit("Two")
    attempt = @progress.quiz_attempts.sole
    score_attempt(attempt, confidence: 0.6)
    answer = @progress.pending_answers.sole
    assert answer.manual_review?
    assert_equal BigDecimal("0.6"), answer.ai_confidence
    assert_nil answer.ai_score
    assert attempt.reload.pending?
  end

  test "an old scoring or cleanup job cannot modify the next attempt" do
    submit("Two")
    previous = @progress.quiz_attempts.sole
    score_attempt(previous, confidence: 0.9)
    assert previous.reload.scored?
    submit("Different")
    @progress.reload.update!(scoring_submitted_at: 20.minutes.ago, scoring_retry_count: ScoringCleanupJob::MAX_RETRIES)

    AiProviderClient.stub(:build, ->(*) { flunk "Stale job called the provider" }) do
      LessonScoringJob.perform_now(@progress.id, previous.id)
      ScoringCleanupJob.perform_now(@progress.id, previous.id)
    end
    answer = @progress.pending_answers.sole
    assert_not answer.manual_review?
    assert_equal "Different", answer.answer_text
    assert_nil @progress.reload.score
    assert @progress.quiz_attempts.ordered.last.pending?
  end

  test "retrying a choice keeps the previous free-text mark" do
    @lesson.update!(retry_incorrect_only: true)
    submit("Two")
    score_attempt(@progress.quiz_attempts.sole, confidence: 0.9)
    result = LessonQuizSubmissionService.new(
      enrollment: @enrollment, lesson: @lesson, answers: { questions(:intro_q2).id.to_s => "4" }
    ).call
    assert_equal 100.0, result[:score]
    assert_not result[:queued_ai_scoring]
  end

  private

  def submit(text)
    LessonQuizSubmissionService.new(
      enrollment: @enrollment, lesson: @lesson, answers: { @question.id.to_s => text, questions(:intro_q2).id.to_s => "4" }
    ).call
  end

  def score_attempt(attempt, confidence:, expected_answer: "2")
    client = Minitest::Mock.new
    result = AiProviderClient::ScoreResult.new(score: 10, confidence: confidence, request_id: "req", input_tokens: 10, output_tokens: 1)
    client.expect(:score_answer, result, question: String, expected_answer: expected_answer, student_answer: String)
    AiProviderClient.stub(:build, client) { LessonScoringJob.perform_now(@progress.id, attempt.id) }
    client.verify
  end
end
