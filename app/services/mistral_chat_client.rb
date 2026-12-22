class MistralChatClient < LlmProviderClient
  private

  def endpoint
    "chat/completions"
  end

  def request_body(system, content, scoring:)
    body = { model: configuration.model, messages: messages(system, content), max_tokens: scoring ? 512 : 16_000 }
    body.merge!(temperature: 0, response_format: { type: "json_object" }) if scoring
    body
  end

  def response_text(payload)
    content = payload.dig("choices", 0, "message", "content")
    return content.to_s.strip unless content.is_a?(Array)

    objects(content).filter_map { |part| part["text"] if part["type"] == "text" }.join("\n").strip
  end

  def metadata(payload)
    { request_id: payload["id"], input_tokens: payload.dig("usage", "prompt_tokens"),
      output_tokens: payload.dig("usage", "completion_tokens") }
  end

  def user_content(user_prompt, design_references, content_assets)
    labelled_images(design_references, "Design reference") +
      labelled_images(content_assets, "Content asset") + [ { type: "text", text: user_prompt } ]
  end

  def labelled_images(images, label)
    images.each_with_index.flat_map do |image, index|
      [
        { type: "text", text: "#{label} image #{index + 1}: #{image.name}" },
        { type: "image_url", image_url: "data:#{image.media_type};base64,#{image.data}" }
      ]
    end
  end
end
