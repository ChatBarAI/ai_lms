require "test_helper"

class LessonFreeTextMarkingTest < ActiveSupport::TestCase
  setup do
    @lesson = lessons(:intro)
    @jev = AiModelConfiguration.create!(
      name: "Jev Marker",
      provider: "typesafe_jev",
      model: "jev-latest",
      base_url: "https://api.typesafe.ai/v1",
      api_key: "jv_live_test",
      context_window_tokens: 64_000,
      enabled_for_marking: true
    )
  end

  test "defaults legacy lessons without free_text_marking_mode based on cbai_api_key" do
    @lesson.update!(cbai_api_key: nil, free_text_marking_mode: nil)
    assert_equal "manual", @lesson.effective_free_text_marking_mode
    assert @lesson.manual_marking?
    assert_includes Lesson.manually_marked, @lesson

    @lesson.update!(cbai_api_key: "cbai-key")
    assert_equal "chatbar", @lesson.effective_free_text_marking_mode
    assert @lesson.chatbar_marking?
    assert @lesson.ai_marking?
    assert_not_includes Lesson.manually_marked, @lesson
  end

  test "explicit manual mode overrides a saved ChatBar API key" do
    @lesson.update!(cbai_api_key: "cbai-key", free_text_marking_mode: "manual")

    assert @lesson.manual_marking?
    assert_not @lesson.ai_marking?
    assert_includes Lesson.manually_marked, @lesson
  end

  test "ai_model mode uses per-lesson model or falls back to site default" do
    SiteSetting.current.update!(default_marking_ai_model_configuration: @jev)
    @lesson.update!(cbai_api_key: nil, free_text_marking_mode: "ai_model", marking_ai_model_configuration: nil)

    assert_equal @jev, @lesson.effective_marking_ai_model_configuration
    assert @lesson.ai_model_marking?
    assert @lesson.ai_marking?
    assert_not @lesson.manual_marking?
    assert_not_includes Lesson.manually_marked, @lesson

    # Disabling the default model safely falls back to manual marking
    @jev.update!(enabled_for_marking: false)
    assert @lesson.reload.manual_marking?
    assert_includes Lesson.manually_marked, @lesson
  end

  test "validates requirements when explicitly selecting chatbar or ai_model" do
    @lesson.cbai_api_key = nil
    @lesson.free_text_marking_mode = "chatbar"
    assert_not @lesson.valid?
    assert_includes @lesson.errors[:free_text_marking_mode], "requires a ChatBar AI API key"

    SiteSetting.current.update!(default_marking_ai_model_configuration: nil)
    @lesson.free_text_marking_mode = "ai_model"
    @lesson.marking_ai_model_configuration = nil
    assert_not @lesson.valid?
    assert_match(/requires an enabled marking AI model/, @lesson.errors[:free_text_marking_mode].first)
  end

  test "decrypts marking keys once until a model or the site default changes" do
    @lesson.update!(cbai_api_key: nil, free_text_marking_mode: "ai_model", marking_ai_model_configuration: @jev)
    FreeTextMarkingPolicy.reset_usable_model_ids

    calls = 0
    ready = AiModelConfiguration.method(:ready_for_marking)
    AiModelConfiguration.stub(:ready_for_marking, -> { calls += 1; ready.call }) do
      3.times { assert Lesson.find(@lesson.id).ai_model_marking? }
      assert_includes Lesson.ai_marked, @lesson
      assert_equal 1, calls

      @jev.update!(enabled_for_marking: false)
      assert_not Lesson.find(@lesson.id).ai_model_marking?
      assert_includes Lesson.manually_marked, @lesson
      assert_equal 2, calls

      SiteSetting.current.update!(brand_name: "Renamed")
      Lesson.find(@lesson.id).ai_model_marking?
      assert_equal 3, calls
    end
  end

  test "keeps a lesson's marking policy until its marking fields change" do
    @lesson.update!(cbai_api_key: "cbai-key", free_text_marking_mode: nil)
    policy = @lesson.marking_policy
    assert_same policy, @lesson.marking_policy
    assert @lesson.chatbar_marking?

    @lesson.free_text_marking_mode = "manual"
    assert_not_same policy, @lesson.marking_policy
    assert @lesson.manual_marking?

    @lesson.reload
    assert @lesson.chatbar_marking?
  end
end
