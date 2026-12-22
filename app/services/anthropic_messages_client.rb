class AnthropicMessagesClient < LlmProviderClient
  private

  def endpoint
    "messages"
  end

  def auth_headers
    { "x-api-key" => configuration.api_key, "anthropic-version" => "2023-06-01" }
  end

  def request_body(system, content, scoring:)
    body = { model: configuration.model, system: system, messages: [ { role: "user", content: content } ],
             max_tokens: scoring ? 512 : 16_000 }
    body[:temperature] = 0 if scoring
    body
  end

  def response_text(payload)
    objects(payload.fetch("content", [])).filter_map { |part| part["text"] if part["type"] == "text" }.join("\n").strip
  end

  def user_content(user_prompt, design_references, content_assets)
    labelled_images(design_references, "Design reference") +
      labelled_images(content_assets, "Content asset") + [ { type: "text", text: user_prompt } ]
  end

  def labelled_images(images, label)
    images.each_with_index.flat_map do |image, index|
      [
        { type: "text", text: "#{label} image #{index + 1}: #{image.name}" },
        {
          type: "image",
          source: { type: "base64", media_type: image.media_type, data: image.data }
        }
      ]
    end
  end
end
