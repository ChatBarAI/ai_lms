require "test_helper"

class Admin::AiModelConfigurationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in users(:admin)
  end

  test "admin can list and edit a configuration encrypted by another application" do
    configuration = unreadable_configuration

    get admin_ai_model_configurations_path
    assert_response :success
    assert_includes response.body, "API key cannot be decrypted"

    get edit_admin_ai_model_configuration_path(configuration)
    assert_response :success
    assert_includes response.body, "The saved AI provider API key cannot be decrypted"
    assert_select "input[name='ai_model_configuration[api_key]'][value]", count: 0
  end

  test "admin can replace an unreadable API key using local encryption" do
    configuration = unreadable_configuration

    patch admin_ai_model_configuration_path(configuration), params: {
      ai_model_configuration: { api_key: "replacement-key", name: "Local model" }
    }

    assert_redirected_to admin_ai_model_configurations_path
    configuration.reload
    assert_equal "replacement-key", configuration.api_key
    assert_equal :configured, configuration.api_key_status
    assert_equal "Local model", configuration.name
    assert_not_includes configuration.api_key_before_type_cast, "replacement-key"
  end

  test "invalid replacement preserves the original ciphertext" do
    configuration = unreadable_configuration
    ciphertext = configuration.api_key_before_type_cast

    patch admin_ai_model_configuration_path(configuration), params: {
      ai_model_configuration: { api_key: "replacement-key", name: "" }
    }

    assert_response :unprocessable_entity
    configuration.reload
    assert_equal ciphertext, configuration.api_key_before_type_cast
    assert_equal :unreadable, configuration.api_key_status
    assert_equal "Imported model", configuration.name
  end

  test "blank replacement preserves an unreadable API key" do
    configuration = unreadable_configuration
    ciphertext = configuration.api_key_before_type_cast

    patch admin_ai_model_configuration_path(configuration), params: {
      ai_model_configuration: { api_key: "", name: "Renamed model" }
    }

    assert_redirected_to admin_ai_model_configurations_path
    configuration.reload
    assert_equal ciphertext, configuration.api_key_before_type_cast
    assert_equal :unreadable, configuration.api_key_status
    assert_equal "Renamed model", configuration.name
  end

  test "blank replacement preserves a readable API key" do
    configuration = AiModelConfiguration.create!(
      name: "Local model", provider: "openai", model: "test-model",
      base_url: "https://api.openai.com/v1", api_key: "existing-key"
    )

    patch admin_ai_model_configuration_path(configuration), params: {
      ai_model_configuration: { api_key: "", name: "Renamed model" }
    }

    assert_redirected_to admin_ai_model_configurations_path
    assert_equal "existing-key", configuration.reload.api_key
    assert_equal "Renamed model", configuration.name
  end

  test "admin can create a TypeSafe AI Jev configuration and set it as default marking model" do
    assert_difference("AiModelConfiguration.count", 1) do
      post admin_ai_model_configurations_path, params: {
        ai_model_configuration: {
          name: "Jev Production",
          provider: "typesafe_jev",
          model: "jev-1.16.0",
          base_url: "https://api.typesafe.ai/v1",
          api_key: "jv_live_secret",
          context_window_tokens: 64_000,
          input_cost_cents_per_million_tokens: 4.2,
          output_cost_cents_per_million_tokens: 0,
          enabled: true,
          enabled_for_marking: true
        }
      }
    end

    assert_redirected_to admin_ai_model_configurations_path
    jev = AiModelConfiguration.find_by!(name: "Jev Production")
    assert_not jev.enabled?
    assert jev.enabled_for_marking?

    patch update_default_marking_model_admin_ai_model_configurations_path, params: {
      site_setting: { default_marking_ai_model_configuration_id: jev.id }
    }
    assert_redirected_to admin_ai_model_configurations_path
    assert_equal jev.id, SiteSetting.current.reload.default_marking_ai_model_configuration_id
  end

  test "admin can test marking on a configuration and sees errors persisted and cleared" do
    config = AiModelConfiguration.create!(
      name: "OpenAI Marker",
      provider: "openai",
      model: "gpt-4.1-mini",
      base_url: "https://api.openai.com/v1",
      api_key: "sk-test",
      enabled_for_marking: true
    )

    failing_client = Object.new
    failing_client.define_singleton_method(:score_answer) { |**| raise AiProviderClient::Error, "Your API key has expired." }

    AiProviderClient.stub(:build, failing_client) do
      post preview_marking_admin_ai_model_configuration_path(config)
    end

    assert_redirected_to admin_ai_model_configurations_path
    assert_not_includes flash[:alert], "Your API key has expired."
    assert_includes flash[:alert], config.reload.last_error
    assert_not_includes config.last_error, "Your API key has expired."

    get admin_ai_model_configurations_path
    assert_includes response.body, config.last_error

    ok_client = Object.new
    ok_client.define_singleton_method(:score_answer) do |**|
      AiProviderClient::ScoreResult.new(score: 10, confidence: nil, request_id: "r1", input_tokens: 20, output_tokens: 4)
    end

    AiProviderClient.stub(:build, ok_client) do
      post preview_marking_admin_ai_model_configuration_path(config)
    end

    assert_redirected_to admin_ai_model_configurations_path
    assert_match(/scored 10\/10/, flash[:notice])
    assert_nil config.reload.last_error
  end

  test "changing provider requires replacing the stored key" do
    config = AiModelConfiguration.create!(name: "Private", api_key: "old-key")
    changes = { provider: "typesafe_jev", base_url: "https://api.typesafe.ai/v1", model: "jev-latest", api_key: "" }

    patch admin_ai_model_configuration_path(config), params: { ai_model_configuration: changes }
    assert_response :unprocessable_entity
    assert_equal "openai", config.reload.provider
    assert_equal "old-key", config.api_key

    patch admin_ai_model_configuration_path(config), params: { ai_model_configuration: changes.merge(api_key: "new-key") }
    assert_redirected_to admin_ai_model_configurations_path
    assert_equal "typesafe_jev", config.reload.provider
    assert_equal "new-key", config.api_key
    assert_not config.update(base_url: "https://api.us.typesafe.ai/v1")
    assert config.errors.of_kind?(:api_key, :new_destination)
  end

  test "unreadable keys put lessons into manual marking and cannot become the default" do
    config = unreadable_configuration
    config.update_columns(enabled_for_marking: true)
    lesson = lessons(:intro)
    lesson.update_columns(free_text_marking_mode: "ai_model", marking_ai_model_configuration_id: config.id)

    assert lesson.reload.manual_marking?
    assert_includes Lesson.manually_marked, lesson
    assert_not SiteSetting.current.update(default_marking_ai_model_configuration: config)
  end

  private

  def unreadable_configuration
    other_key_provider = ActiveRecord::Encryption::DerivedSecretKeyProvider.new("another-application-secret")
    configuration = ActiveRecord::Encryption.with_encryption_context(key_provider: other_key_provider) do
      AiModelConfiguration.create!(
        name: "Imported model", provider: "openai", model: "test-model",
        base_url: "https://api.openai.com/v1", api_key: "original-key"
      )
    end
    configuration.reload
    assert_equal :unreadable, configuration.api_key_status
    configuration
  end
end
