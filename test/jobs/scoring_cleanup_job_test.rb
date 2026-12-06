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

  test "leaves answers for manual marking when the lesson lost its ChatBar key" do
    @lesson.update!(cbai_api_key: nil)

    assert_no_enqueued_jobs do
      ScoringCleanupJob.perform_now(@progress.id)
    end

    assert_nil @answer.reload.ai_score
  end

  test "still fails to 0 after retries when the lesson has a key" do
    @lesson.update!(cbai_api_key: "k")

    CbaiClient.stub(:new, Object.new) do
      ScoringCleanupJob.perform_now(@progress.id)
    end

    assert_equal 0, @answer.reload.ai_score
  end
end
