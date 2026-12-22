class OpenaiResponsesClient < LlmProviderClient
  private

  def endpoint
    "responses"
  end

  def request_body(system, content, scoring:)
    body = { model: configuration.model, input: messages(system, content), max_output_tokens: scoring ? 2048 : 16_000 }
    if scoring
      body[:store] = false
      body[:text] = { format: { type: "json_schema", name: "quiz_score", strict: true, schema: LlmAnswerScoringPrompt::SCORE_SCHEMA } }
    end
    body
  end

  def response_text(payload)
    objects(payload.fetch("output", [])).flat_map { |item| objects(item.fetch("content", [])) }
           .filter_map { |part| part["text"] if part["type"] == "output_text" }.join("\n").strip
  end

  def user_content(user_prompt, design_references, content_assets)
    [ { type: "input_text", text: user_prompt } ] +
      labelled_images(design_references, "Design reference") +
      labelled_images(content_assets, "Content asset")
  end

  def labelled_images(images, label)
    images.each_with_index.flat_map do |image, index|
      [
        { type: "input_text", text: "#{label} image #{index + 1}: #{image.name}" },
        {
          type: "input_image", image_url: "data:#{image.media_type};base64,#{image.data}", detail: "high"
        }
      ]
    end
  end
end
