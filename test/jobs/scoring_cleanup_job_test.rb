require "test_helper"

class ScoringCleanupJobTest < ActiveJob::TestCase
  setup do
    @enrollment = enrollments(:student_in_algebra)
    @lesson = lessons(:intro)
    questions(:intro_q1).update!(kind: :free_text)
    @answer = QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q1), answer_text: "my answer")
    @progress = progresses(:student_intro)
    @progress.update!(status: :in_progress, score: nil,
                      scoring_submitted_at: 20.minutes.ago,
                      scoring_retry_count: ScoringCleanupJob::MAX_RETRIES)
  end

  test "retries only once per interval and leaves unscored answers pending" do
    @lesson.update!(cbai_api_key: "test-key")
    @progress.update!(scoring_retry_count: 0)
    attempt = @progress.quiz_attempts.create!(
      enrollment: @enrollment, lesson: @lesson, attempt_number: 1, status: :pending, submitted_at: 20.minutes.ago
    )
    assert_enqueued_jobs 2, only: [ LessonScoringJob, ScoringCleanupJob ] do
      2.times { ScoringCleanupJob.perform_now(@progress.id, attempt.id) }
    end
    assert_enqueued_with(job: LessonScoringJob, args: [ @progress.id, attempt.id ])
    assert_equal 1, @progress.reload.scoring_retry_count
    assert_nil @answer.reload.ai_score
    assert_not @answer.manual_review?
    assert attempt.reload.pending?
  end

  test "leaves answers for manual marking when the lesson lost its ChatBar key" do
    @lesson.update!(cbai_api_key: nil)

    assert_no_enqueued_jobs do
      ScoringCleanupJob.perform_now(@progress.id)
    end

    assert_nil @answer.reload.ai_score
  end

  test "hands unanswered questions to a human after retries without assigning a failing grade" do
    @lesson.update!(cbai_api_key: "k")

    CbaiClient.stub(:new, Object.new) do
      ScoringCleanupJob.perform_now(@progress.id)
    end

    assert_nil @answer.reload.ai_score
    assert_nil @progress.reload.score
    assert @answer.manual_review?
    assert_includes QuestionAnswer.awaiting_human, @answer
    assert_not_includes QuestionAnswer.awaiting_ai, @answer

    ManualAnswerScorer.call(@answer, 8)
    assert_equal 8, @answer.reload.ai_score
    assert_not_nil @progress.reload.score
  end
end
