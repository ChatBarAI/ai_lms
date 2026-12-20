class LlmProviderClient < AiProviderClient
  def generate(system_prompt:, user_prompt:, design_references: [], content_assets: [])
    content = user_content(user_prompt, design_references, content_assets)
    request_json(request_body(system_prompt, content, scoring: false)) do |payload|
      html = response_text(payload)
      raise ProviderError, "AI provider returned no HTML" if html.blank?

      html = html.sub(/\A```(?:html)?\s*/i, "").sub(/\s*```\z/, "")
      Result.new(html: html, **metadata(payload))
    end
  end

  def score_answer(question:, student_answer:, expected_answer:)
    system = LlmAnswerScoringPrompt.system_prompt(configuration)
    prompt = LlmAnswerScoringPrompt.user_prompt(question: question, student_answer: student_answer, expected_answer: expected_answer)
    request_json(request_body(system, prompt, scoring: true), scoring: true) do |payload|
      text = response_text(payload)
      if text.blank? || payload["status"] == "incomplete"
        reason = payload.dig("incomplete_details", "reason")
        detail = reason == "max_output_tokens" ? " (max_output_tokens)" : ""
        raise ProviderError.new("AI provider returned no complete score#{detail}", request_id: payload["id"])
      end

      ScoreResult.new(score: LlmAnswerScoringPrompt.parse_score(text), confidence: nil, **metadata(payload))
    end
  end

  private

  def messages(system, content)
    [ { role: "system", content: system }, { role: "user", content: content } ]
  end
end
