require "json"
require "net/http"
require "uri"

class TavusClient
  class Error < StandardError; end
  class InvalidApiKey < Error; end
  class InvalidPersona < Error; end

  DEFAULT_BASE_URL = ENV.fetch("TAVUS_BASE_URL", "https://tavusapi.com").freeze

  def initialize(api_key:, base_url: DEFAULT_BASE_URL)
    @api_key = api_key.to_s.strip
    @base_url = base_url
    raise Error, "Missing Tavus API key" if @api_key.empty?
  end

  # PALs were previously called personas in Tavus. Verification never starts a call.
  def verify_persona!(persona_id)
    request(Net::HTTP::Get, "/v2/pals/#{encoded_id(persona_id)}")
    true
  end

  def create_conversation(persona_id:, replica_id: nil, context: nil, name: nil)
    body = {
      pal_id: persona_id.to_s.strip,
      require_auth: true,
      max_participants: 2,
      properties: {
        max_call_duration: 1800,
        participant_left_timeout: 10,
        participant_absent_timeout: 60
      }
    }
    raise Error, "Missing Tavus PAL ID" if body[:pal_id].empty?

    body[:face_id] = replica_id.to_s.strip if replica_id.to_s.strip != ""
    body[:conversational_context] = context if context.to_s.strip != ""
    body[:conversation_name] = name if name.to_s.strip != ""
    result = JSON.parse(request(Net::HTTP::Post, "/v2/conversations", body))
    unless result.is_a?(Hash) && result.values_at("conversation_id", "conversation_url", "meeting_token").all? { |value| value.is_a?(String) && !value.strip.empty? }
      raise Error, "Tavus did not return a private conversation and meeting token"
    end

    result.slice("conversation_id", "conversation_url", "meeting_token")
  rescue JSON::ParserError
    raise Error, "Invalid JSON from Tavus"
  end

  def end_conversation(conversation_id)
    request(Net::HTTP::Post, "/v2/conversations/#{encoded_id(conversation_id)}/end")
    true
  end

  private

  def encoded_id(value)
    id = value.to_s.strip
    raise Error, "Missing Tavus resource ID" if id.empty?

    URI.encode_www_form_component(id)
  end

  def request(method, path, body = nil)
    uri = URI.join(@base_url, path)
    unless %w[http https].include?(uri.scheme) && uri.host.present?
      raise Error, "Invalid Tavus API URL"
    end

    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 30) do |http|
      req = method.new(uri.request_uri)
      req["x-api-key"] = @api_key
      req["Accept"] = "application/json"
      if body
        req["Content-Type"] = "application/json"
        req.body = JSON.generate(body)
      end
      http.request(req)
    end

    case response
    when Net::HTTPSuccess
      response.body
    when Net::HTTPUnauthorized, Net::HTTPForbidden
      raise InvalidApiKey, "Tavus rejected the API key"
    when Net::HTTPNotFound
      raise InvalidPersona, "Tavus could not find that resource for this API key"
    else
      # Provider error bodies can echo credentials or conversation details.
      raise Error, "Tavus API error #{response.code}"
    end
  rescue *OutboundConnectionError::ERRORS => error
    raise Error, OutboundConnectionError.message(error, host: URI.parse(@base_url).host, service: "Tavus")
  end
end
