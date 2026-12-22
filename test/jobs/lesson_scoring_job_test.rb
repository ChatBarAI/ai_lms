require "test_helper"

class LessonScoringJobTest < ActiveJob::TestCase
  setup do
    @enrollment = enrollments(:student_in_algebra)
    @lesson = lessons(:intro)
    @lesson.update!(cbai_api_key: "test-key")
    # Reuse the fixture progress record (student_intro) rather than creating a duplicate
    @progress = progresses(:student_intro)
    @progress.update!(status: :in_progress, score: nil)
  end

  test "scores free-text answers via CBAI and updates progress" do
    questions(:intro_q1).update!(kind: :free_text, correct_answer: "Two", points: 1)
    questions(:intro_q2).update!(kind: :multiple_choice, correct_answer: "4", points: 1)

    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q1), answer_text: "Two-ish")
    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q2), answer_text: "4")

    client_mock = Minitest::Mock.new
    # score_answer called once for the free-text question
    client_mock.expect(:score_answer, 8, question: "What is 1 + 1?", student_answer: "Two-ish", expected_answer: "Two")

    CbaiClient.stub(:new, client_mock) do
      LessonScoringJob.new.perform(@progress.id)
    end

    client_mock.verify

    qa_ft = QuestionAnswer.find_by!(enrollment: @enrollment, question: questions(:intro_q1))
    assert_equal 8, qa_ft.ai_score
    assert_not_nil qa_ft.scored_at

    @progress.reload
    # free-text: (8/10)*1 = 0.8; MC correct: 1.0; total = 1.8/2 * 100 = 90%
    assert_equal 90.0, @progress.score.to_f
    assert @progress.completed?
  end

  test "skips scoring when no CBAI api key on lesson" do
    @lesson.update!(cbai_api_key: nil)
    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q1), answer_text: "2")

    assert_no_changes("@progress.reload.score") do
      LessonScoringJob.new.perform(@progress.id)
    end
  end

  test "continues scoring remaining questions when one CBAI call fails" do
    questions(:intro_q1).update!(kind: :free_text, correct_answer: "Two", points: 1)
    questions(:intro_q2).update!(kind: :free_text, correct_answer: "Four", points: 1)

    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q1), answer_text: "Two")
    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q2), answer_text: "Four")

    call_count = 0
    stubbed_client = Object.new
    stubbed_client.define_singleton_method(:score_answer) do |student_answer:, **|
      call_count += 1
      raise CbaiClient::Error, "network timeout" if student_answer == "Two"
      9
    end

    CbaiClient.stub(:new, stubbed_client) do
      LessonScoringJob.new.perform(@progress.id)
    end

    assert_equal 2, call_count
    # First question's ai_score stays nil (error), second succeeds
    qa1 = QuestionAnswer.find_by!(enrollment: @enrollment, question: questions(:intro_q1))
    qa2 = QuestionAnswer.find_by!(enrollment: @enrollment, question: questions(:intro_q2))
    assert_nil qa1.ai_score
    assert_not_nil qa1.scoring_error
    assert_not_includes qa1.scoring_error, "network timeout"
    assert_equal 9, qa2.ai_score
    assert_nil qa2.scoring_error
    assert_equal qa1.scoring_error, @progress.reload.scoring_error
  end

  test "is a no-op for a non-existent progress id" do
    assert_nothing_raised { LessonScoringJob.new.perform(-1) }
  end

  test "scores true/false answers against a legacy free-text correct answer" do
    questions(:intro_q1).update_columns(kind: Question.kinds[:true_false], correct_answer: "T", choices: nil)
    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q1), answer_text: "true")
    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q2), answer_text: "4")

    LessonScoringJob.new.perform(@progress.id)

    assert_equal 100.0, @progress.reload.score.to_f
  end

  test "a passing AI score leaves the lesson in progress while a required material is not done" do
    @lesson.lesson_materials.create!(title: "Watch", kind: :html, body: "x", required: true)
    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q1), answer_text: "2")
    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q2), answer_text: "4")

    LessonScoringJob.new.perform(@progress.id)

    assert_equal 100.0, @progress.reload.score.to_f
    assert @progress.in_progress?
  end

  test "scores free-text answers via configured AI model (Jev) and stores confidence" do
    jev = AiModelConfiguration.create!(
      name: "Jev Marker",
      provider: "typesafe_jev",
      model: "jev-1.16.0",
      base_url: "https://api.typesafe.ai/v1",
      api_key: "jv_live_test",
      context_window_tokens: 64_000,
      enabled_for_marking: true
    )
    @lesson.update!(cbai_api_key: nil, free_text_marking_mode: "ai_model", marking_ai_model_configuration: jev)
    questions(:intro_q1).update!(kind: :free_text, correct_answer: "Two", points: 1)
    questions(:intro_q2).update!(kind: :multiple_choice, correct_answer: "4", points: 1)

    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q1), answer_text: "Two")
    QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q2), answer_text: "4")

    stub_client = Object.new
    stub_client.define_singleton_method(:score_answer) do |question:, student_answer:, expected_answer:|
      raise "unexpected input" unless question == "What is 1 + 1?" && student_answer == "Two" && expected_answer == "Two"

      AiProviderClient::ScoreResult.new(score: 9, confidence: 0.94, request_id: "req_1", input_tokens: 80, output_tokens: 0)
    end

    AiProviderClient.stub(:build, stub_client) do
      LessonScoringJob.new.perform(@progress.id)
    end

    qa_ft = QuestionAnswer.find_by!(enrollment: @enrollment, question: questions(:intro_q1))
    assert_equal 9, qa_ft.ai_score
    assert_equal BigDecimal("0.94"), qa_ft.ai_confidence
    assert_not_nil qa_ft.scored_at

    # (9/10)*1 + 1.0 = 1.9/2 * 100 = 95%
    assert_equal 95.0, @progress.reload.score.to_f
    assert @progress.completed?
  end

  test "records provider error on answer, progress, and AI model configuration when LLM marking fails" do
    llm = AiModelConfiguration.create!(
      name: "Expired OpenAI",
      provider: "openai",
      model: "gpt-4.1-mini",
      base_url: "https://api.openai.com/v1",
      api_key: "sk-expired",
      enabled_for_marking: true
    )
    @lesson.update!(cbai_api_key: nil, free_text_marking_mode: "ai_model", marking_ai_model_configuration: llm)
    questions(:intro_q1).update!(kind: :free_text, correct_answer: "Two", points: 1)
    qa = QuestionAnswer.create!(enrollment: @enrollment, question: questions(:intro_q1), answer_text: "Two")

    failing_client = Object.new
    failing_client.define_singleton_method(:score_answer) do |**|
      raise AiProviderClient::Error, "Your API key has expired."
    end

    AiProviderClient.stub(:build, failing_client) do
      LessonScoringJob.new.perform(@progress.id)
    end

    assert_nil qa.reload.ai_score
    assert_not_nil qa.scoring_error
    assert_not_includes qa.scoring_error, "Your API key has expired."
    assert_equal qa.scoring_error, @progress.reload.scoring_error
    assert_equal qa.scoring_error, llm.reload.last_error
    assert_not_nil llm.last_error_at
  end
end
