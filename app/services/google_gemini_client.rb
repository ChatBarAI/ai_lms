class GoogleGeminiClient < LlmProviderClient
  private

  def endpoint
    "models/#{configuration.model}:generateContent"
  end

  def auth_headers
    { "x-goog-api-key" => configuration.api_key }
  end

  def request_body(system, content, scoring:)
    options = { maxOutputTokens: scoring ? 2048 : 16_000 }
    if scoring
      options.merge!(temperature: 0, responseMimeType: "application/json", responseJsonSchema: LlmAnswerScoringPrompt::SCORE_SCHEMA)
    end
    {
      systemInstruction: { parts: [ { text: system } ] },
      contents: [ { role: "user", parts: scoring ? [ { text: content } ] : content } ],
      generationConfig: options
    }
  end

  def response_text(payload)
    objects(payload.fetch("candidates", [])).flat_map { |candidate| objects(candidate.dig("content", "parts") || []) }
           .filter_map { |part| part["text"] }.join("\n").strip
  end

  def metadata(payload)
    { request_id: payload["responseId"], input_tokens: payload.dig("usageMetadata", "promptTokenCount"),
      output_tokens: payload.dig("usageMetadata", "candidatesTokenCount") }
  end

  def user_content(user_prompt, design_references, content_assets)
    labelled_images(design_references, "Design reference") +
      labelled_images(content_assets, "Content asset") + [ { text: user_prompt } ]
  end

  def labelled_images(images, label)
    images.each_with_index.flat_map do |image, index|
      [
        { text: "#{label} image #{index + 1}: #{image.name}" },
        { inlineData: { mimeType: image.media_type, data: image.data } }
      ]
    end
  end
end
