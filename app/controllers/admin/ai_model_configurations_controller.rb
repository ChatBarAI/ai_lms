class Admin::AiModelConfigurationsController < Admin::BaseController
  before_action :set_configuration, only: [ :edit, :update, :destroy, :test_marking ]

  def index
    @configurations = AiModelConfiguration.order(:name)
    @marking_configurations = AiModelConfiguration.ready_for_marking
    @site_setting = SiteSetting.current
  end

  def update_default_marking_model
    site_setting = SiteSetting.current
    model_id = params.dig(:site_setting, :default_marking_ai_model_configuration_id).presence
    if site_setting.update(default_marking_ai_model_configuration_id: model_id)
      redirect_to admin_ai_model_configurations_path, notice: t("marking.updated")
    else
      redirect_to admin_ai_model_configurations_path,
                  alert: site_setting.errors.full_messages.to_sentence
    end
  end

  def new
    defaults = AiModelConfiguration::PROVIDERS.fetch("openai")
    @configuration = AiModelConfiguration.new(
      provider: "openai", model: defaults.fetch(:default_model), base_url: defaults.fetch(:base_url)
    )
  end

  def create
    @configuration = AiModelConfiguration.new(configuration_params.merge(created_by: current_user))
    if @configuration.save
      redirect_to admin_ai_model_configurations_path, notice: "AI model configuration created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    attributes = configuration_params
    attributes = attributes.except(:api_key) if attributes[:api_key].blank?
    if @configuration.update_with_api_key_recovery(attributes)
      redirect_to admin_ai_model_configurations_path, notice: "AI model configuration updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def test_marking
    unless @configuration.supports_marking? && @configuration.api_key_configured?
      redirect_to admin_ai_model_configurations_path, alert: t("marking.not_ready")
      return
    end

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    result = AiProviderClient.build(@configuration).score_answer(
      question: "What is 2 + 2?",
      expected_answer: "4",
      student_answer: "4"
    )
    elapsed_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
    @configuration.clear_error!

    confidence_note = result.confidence ? t("marking.test_confidence", value: (result.confidence * 100).round(1)) : ""
    redirect_to admin_ai_model_configurations_path,
                notice: t("marking.test_success", name: @configuration.name, score: result.score, time: elapsed_ms, confidence: confidence_note)
  rescue AiProviderClient::Error => e
    message = AiProviderClient.safe_error(e)
    @configuration.record_error!(message)
    redirect_to admin_ai_model_configurations_path,
                alert: t("marking.test_error", name: @configuration.name, message: message)
  end

  def destroy
    if @configuration.destroy
      redirect_to admin_ai_model_configurations_path, notice: "AI model configuration deleted.", status: :see_other
    else
      redirect_to admin_ai_model_configurations_path,
                  alert: @configuration.errors.full_messages.to_sentence, status: :see_other
    end
  end

  private

  def set_configuration
    @configuration = AiModelConfiguration.find(params[:id])
  end

  def configuration_params
    params.require(:ai_model_configuration)
          .permit(:name, :description, :provider, :model, :api_key, :base_url, :system_prompt,
                  :marking_prompt, :minimum_marking_confidence, :enabled, :enabled_for_marking,
                  :context_window_tokens, :input_cost_cents_per_million_tokens,
                  :output_cost_cents_per_million_tokens)
  end
end
