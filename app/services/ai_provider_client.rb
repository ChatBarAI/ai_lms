require "net/http"
require "json"

class AiProviderClient
  class Error < StandardError; end

  # Only locally generated diagnostics may reach logs, reports or flash messages.
  class ProviderError < Error
    def initialize(message, request_id: nil)
      reference = request_id.to_s
      message = "#{message} (request #{reference})" if reference.match?(/\A[A-Za-z0-9_-]{1,100}\z/)
      super(message)
    end
  end

  def self.safe_error(error)
    error.is_a?(ProviderError) ? error.message : "The marking provider could not score this answer."
  end

  Result = Data.define(:html, :request_id, :input_tokens, :output_tokens)
  ScoreResult = Data.define(:score, :confidence, :request_id, :input_tokens, :output_tokens)
  ImageInput = Data.define(:name, :media_type, :data)

  def self.build(configuration)
    case configuration.provider
    when "openai"
      OpenaiResponsesClient.new(configuration)
    when "anthropic"
      AnthropicMessagesClient.new(configuration)
    when "google"
      GoogleGeminiClient.new(configuration)
    when "mistral"
      MistralChatClient.new(configuration)
    when "typesafe_jev"
      TypesafeJevClient.new(configuration)
    else
      raise Error, "Unsupported AI provider: #{configuration.provider}"
    end
  end

  def initialize(configuration)
    @configuration = configuration
  end

  private

  attr_reader :configuration

  def request_json(body, scoring: false)
    raise ProviderError, "The AI configuration has no API key" if configuration.api_key.blank?

    uri = URI.join(configuration.base_url.chomp("/") + "/", endpoint)
    request = Net::HTTP::Post.new(uri, auth_headers)
    request["Content-Type"] = "application/json"
    request["Accept"] = "application/json"
    request.body = JSON.generate(body)
    response = scoring ? perform_request(uri, request, read_timeout: scoring_timeout) : perform_request(uri, request)
    unless response.is_a?(Net::HTTPSuccess)
      raise ProviderError.new("AI provider returned HTTP #{response.code.to_i}", request_id: response["x-request-id"])
    end

    payload = JSON.parse(response.body.to_s)
    raise ProviderError, "AI provider returned an invalid response" unless payload.is_a?(Hash)

    yield payload
  rescue JSON::ParserError, TypeError, KeyError
    raise ProviderError, "AI provider returned an invalid response"
  rescue Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::HTTPBadResponse
    raise ProviderError, "AI provider request failed"
  rescue URI::InvalidURIError
    raise ProviderError, "Invalid AI provider endpoint"
  end

  def objects(value)
    return value if value.is_a?(Array) && value.all?(Hash)

    raise ProviderError, "Invalid AI response format"
  end

  def auth_headers
    { "Authorization" => "Bearer #{configuration.api_key}" }
  end

  def scoring_timeout
    60
  end

  def perform_request(uri, request, read_timeout: 180)
    Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 10, read_timeout: read_timeout) do |http|
      http.request(request)
    end
  end

  def metadata(payload)
    { request_id: payload["id"], input_tokens: payload.dig("usage", "input_tokens"),
      output_tokens: payload.dig("usage", "output_tokens") }
  end
end
