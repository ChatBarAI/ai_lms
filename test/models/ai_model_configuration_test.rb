require "test_helper"

class AiModelConfigurationTest < ActiveSupport::TestCase
  test "accepts the official host for the selected provider" do
    configuration = AiModelConfiguration.new(
      name: "OpenAI", provider: "openai", model: "gpt-5.1",
      base_url: "https://api.openai.com/v1"
    )

    assert configuration.valid?
  end

  test "rejects private and unapproved provider hosts" do
    configuration = AiModelConfiguration.new(
      name: "Internal", provider: "openai", model: "gpt-5.1",
      base_url: "https://127.0.0.1/v1"
    )

    assert_not configuration.valid?
    assert_includes configuration.errors[:base_url], "must use an approved HTTPS provider host"
  end

  test "rejects credentials embedded in a provider URL" do
    configuration = AiModelConfiguration.new(
      name: "Unsafe", provider: "openai", model: "gpt-5.1",
      base_url: "https://user:password@api.openai.com/v1"
    )

    assert_not configuration.valid?
  end

  test "accepts TypeSafe AI Jev hosts and restricts System One models to quiz marking" do
    jev = AiModelConfiguration.create!(
      name: "Jev Fast Marker",
      provider: "typesafe_jev",
      model: "jev-1.16.0",
      base_url: "https://api.us.typesafe.ai/v1",
      api_key: "jv_live_test",
      context_window_tokens: 64_000,
      input_cost_cents_per_million_tokens: 4.2,
      output_cost_cents_per_million_tokens: 0,
      enabled: true,
      enabled_for_marking: true
    )

    assert jev.system_one?
    assert_not jev.supports_design?
    assert jev.supports_marking?
    assert_not jev.enabled?
    assert jev.enabled_for_marking?
    assert jev.marking_ready?
    assert_not_includes AiModelConfiguration.for_design, jev
    assert_not_includes AiModelConfiguration.enabled, jev
    assert_includes AiModelConfiguration.for_marking, jev
    assert_instance_of TypesafeJevClient, AiProviderClient.build(jev)
  end

  test "form data and saved models use the same default marking prompt for each provider" do
    AiModelConfiguration::PROVIDERS.each_key do |provider|
      expected = provider == "typesafe_jev" ? TypesafeJevClient::DEFAULT_INSTRUCTIONS : LlmAnswerScoringPrompt::DEFAULT_SYSTEM_PROMPT

      assert_equal expected, AiModelConfiguration.providers_for_form.dig(provider, :default_marking_prompt), provider
      assert_equal expected, AiModelConfiguration.new(provider: provider).default_marking_prompt, provider
    end
  end
end
