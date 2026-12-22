class FreeTextAnswerScorer
  Result = Data.define(:score, :confidence)
  attr_reader :policy, :configuration

  def initialize(lesson:)
    @policy = lesson.marking_policy
    @configuration = policy.effective_marking_ai_model_configuration if policy.ai_model_marking?
    @lesson = lesson
  end

  def score_answer(**inputs)
    if configuration
      @client ||= AiProviderClient.build(configuration)
      @client.score_answer(**inputs)
    elsif policy.chatbar_marking?
      @client ||= CbaiClient.new(api_key: @lesson.cbai_api_key)
      Result.new(score: @client.score_answer(**inputs), confidence: nil)
    else
      raise AiProviderClient::Error, "No AI marking provider is active for this lesson"
    end
  end
end
