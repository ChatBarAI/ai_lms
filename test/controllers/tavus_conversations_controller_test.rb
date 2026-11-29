require "test_helper"

class TavusConversationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @course = courses(:algebra)
    @lesson = lessons(:intro)
    @lesson.update!(ai_tutor_provider: "tavus", tavus_api_key: "private-key", tavus_persona_id: "pal1", cbai_display_mode: "popup")
    @url = course_lesson_tavus_conversation_path(@course, @lesson)
    @ended = []
    ended = @ended
    @client = Object.new
    @client.define_singleton_method(:create_conversation) do |**options|
      { "conversation_id" => "c1", "conversation_url" => "https://tavus.daily.co/c1", "meeting_token" => "meeting-token" }
    end
    @client.define_singleton_method(:end_conversation) { |id| ended << id }
  end

  test "page rendering exposes no Tavus key and creates no conversation" do
    TavusClient.stub(:new, ->(**) { flunk "Page view must not start a conversation" }) do
      get course_lesson_path(@course, @lesson)
    end
    assert_response :success
    assert_select '[data-controller="tavus-embed"]'
    assert_select 'video[data-tavus-embed-target="video"][autoplay][playsinline]'
    assert_select '[data-controller="tavus-embed"][data-tavus-embed-start-url-value=?][data-tavus-embed-end-url-value=?]', @url, @url
    assert_select 'button[data-tavus-embed-target="playButton"][data-action="click->tavus-embed#resumePlayback"]'
    assert_not_includes response.body, "private-key"
  end

  test "page passes the configured SDK and hidden tab timeout to the tutor" do
    SiteSetting.current.update!(daily_sdk_version: "0.95.0", ai_tutor_hidden_tab_seconds: 90)
    get course_lesson_path(@course, @lesson)
    assert_select '[data-controller="tavus-embed"][data-tavus-embed-hidden-timeout-value="90"]' \
                  '[data-tavus-embed-sdk-url-value="https://unpkg.com/@daily-co/daily-js@0.95.0/dist/daily.js"]'
    assert_select 'button[data-tavus-embed-target="muteButton"][aria-label="Mute microphone"][disabled]'
  end

  test "readers start private calls and close them using a lesson-bound token" do
    TavusClient.stub(:new, @client) do
      post @url, as: :json
      assert_response :success
      payload = response.parsed_body
      assert_equal "meeting-token", payload["meeting_token"]
      assert_equal "Guest", payload["participant_name"]
      assert_not_includes response.body, "private-key"
      assert_includes response.headers["Cache-Control"], "no-store"

      delete @url, params: { close_token: "forged" }, as: :json
      assert_response :forbidden
      assert_empty @ended

      delete @url, params: { close_token: payload["close_token"] }, as: :json
      assert_response :no_content
      assert_equal [ "c1" ], @ended
    end
  end

  test "conversation context is only the instructor's text, never course or lesson titles" do
    sent = []
    @client.define_singleton_method(:create_conversation) do |**options|
      sent << options
      { "conversation_id" => "c1", "conversation_url" => "https://tavus.daily.co/c1", "meeting_token" => "meeting-token" }
    end

    TavusClient.stub(:new, @client) do
      post @url, as: :json
      @lesson.update!(tavus_context: "Focus on factoring quadratics.")
      post @url, as: :json
    end

    assert_nil sent.first[:context]
    assert_equal "Focus on factoring quadratics.", sent.last[:context]
    assert_not_includes sent.last[:context], @course.title
  end

  test "participant name comes from the current account settings on each call" do
    user = users(:student)
    sign_in user
    TavusClient.stub(:new, @client) do
      post @url, params: { participant_name: "Jimmy" }, as: :json
      assert_response :success
      assert_equal user.name, response.parsed_body["participant_name"]

      user.update!(name: "Updated Account Name")
      post @url, as: :json
      assert_response :success
      assert_equal "Updated Account Name", response.parsed_body["participant_name"]

      user.update!(name: " ")
      post @url, as: :json
      assert_response :success
      assert_equal "Learner", response.parsed_body["participant_name"]
      assert_not_includes response.body, user.email
    end
  end

  test "another browser cannot close a reader's conversation" do
    TavusClient.stub(:new, @client) do
      post @url, as: :json
      token = response.parsed_body.fetch("close_token")
      other_browser = open_session
      other_browser.delete @url, params: { close_token: token }, as: :json
      assert_equal 403, other_browser.response.status
      assert_empty @ended
    end
  end

  test "draft access is denied before contacting Tavus" do
    @lesson.update!(published_at: nil)
    TavusClient.stub(:new, ->(**) { flunk "Unauthorized call" }) do
      post @url, as: :json
    end
    assert_response :forbidden
  end

  test "a conversation token cannot be used for another lesson" do
    other_lesson = lessons(:advanced)
    other_lesson.update!(ai_tutor_provider: "tavus", tavus_api_key: "other-key", tavus_persona_id: "pal2")
    TavusClient.stub(:new, @client) do
      post @url, as: :json
      assert_response :success
      token = response.parsed_body.fetch("close_token")
      delete course_lesson_tavus_conversation_path(@course, other_lesson), params: { close_token: token }, as: :json
      assert_response :forbidden
      assert_empty @ended
      delete @url, params: { close_token: token }, as: :json
      assert_response :no_content
    end
  end

  test "provider failures are useful without exposing credentials" do
    @client.define_singleton_method(:create_conversation) { |**| raise TavusClient::Error, "failure" }
    TavusClient.stub(:new, @client) { post @url, as: :json }
    assert_response :bad_gateway
    assert_equal "Could not start avatar. Please try again.", response.parsed_body["error"]
  end

  test "lesson order locks also block conversation creation" do
    @course.update!(sequential_lessons: true)
    @lesson = lessons(:advanced)
    @lesson.update!(ai_tutor_provider: "tavus", tavus_api_key: "key", tavus_persona_id: "pal1")
    sign_in users(:student)
    TavusClient.stub(:new, ->(**) { flunk "Locked lessons must not start calls" }) do
      post course_lesson_tavus_conversation_path(@course, @lesson), as: :json
    end
    assert_response :forbidden
  end

  test "edit forms mask saved Tavus credentials" do
    sign_in users(:instructor)
    get edit_course_lesson_path(@course, @lesson)
    assert_response :success
    assert_select 'input[name="lesson[tavus_api_key]"][type="password"]' do |inputs|
      assert inputs.all? { |input| input["value"].blank? }
    end
    assert_not_includes response.body, "private-key"
  end
end
