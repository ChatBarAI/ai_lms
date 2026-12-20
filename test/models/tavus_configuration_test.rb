require "test_helper"

class TavusConfigurationTest < ActiveSupport::TestCase
  test "Tavus tutors require lesson credentials" do
    lesson = lessons(:intro)
    lesson.ai_tutor_provider = "tavus"
    assert_not lesson.valid?
    assert_includes lesson.errors[:tavus_api_key], "can't be blank"
    assert_includes lesson.errors[:tavus_persona_id], "can't be blank"
    lesson.assign_attributes(tavus_api_key: "key", tavus_persona_id: "pal1")
    assert lesson.valid?
    assert lesson.tavus_enabled?
  end

  test "Tavus API key is encrypted at rest" do
    lesson = lessons(:intro)
    lesson.update!(ai_tutor_provider: "tavus", tavus_api_key: "tavus-secret-key", tavus_persona_id: "pal1")

    ciphertext = Lesson.lease_connection.select_value("SELECT tavus_api_key FROM lessons WHERE id = #{lesson.id.to_i}")
    assert_not_includes ciphertext, "tavus-secret-key"
    assert_equal "tavus-secret-key", lesson.reload.tavus_api_key
    assert_equal "tavus-secret-key", lesson.tavus_api_key_in_database
  end

  test "hidden tutors never start conversations" do
    lesson = lessons(:intro)
    lesson.assign_attributes(ai_tutor_provider: "tavus", tavus_api_key: "key", tavus_persona_id: "pal1", cbai_display_mode: "none")
    assert_not lesson.tavus_enabled?
    lesson.cbai_display_mode = "drawer"
    assert lesson.tavus_enabled?
    lesson.ai_tutor_provider = "anam"
    assert_not lesson.tavus_enabled?
  end

  test "lesson assignment keeps masked keys and verifies changed PALs" do
    lesson = lessons(:intro)
    lesson.update!(ai_tutor_provider: "tavus", tavus_api_key: "saved-key", tavus_persona_id: "pal1")
    params = ActionController::Parameters.new(lesson: { title: "Renamed", tavus_api_key: "  " })
    TavusClient.stub(:new, ->(**) { flunk "Unchanged credentials must not be verified" }) do
      assert LessonFormAssignmentService.new(lesson: lesson, params: params).call
    end
    assert_equal "saved-key", lesson.tavus_api_key

    client = Object.new
    client.define_singleton_method(:verify_persona!) { |id| raise TavusClient::InvalidPersona, "Invalid PAL" }
    params = ActionController::Parameters.new(lesson: { tavus_persona_id: "bad-pal" })
    TavusClient.stub(:new, client) do
      assert_not LessonFormAssignmentService.new(lesson: lesson, params: params).call
    end
    assert_includes lesson.errors[:tavus_persona_id], "could not be verified: Invalid PAL"
  end

  test "removing a saved lesson key is explicit" do
    lesson = lessons(:intro)
    lesson.update!(tavus_api_key: "saved-key")
    params = ActionController::Parameters.new(lesson: { tavus_api_key: "", remove_tavus_api_key: "1", ai_tutor_provider: "none" })
    assert LessonFormAssignmentService.new(lesson: lesson, params: params).call
    assert_nil lesson.tavus_api_key
  end
end
