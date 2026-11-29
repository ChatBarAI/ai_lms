require "test_helper"

class TavusClientTest < ActiveSupport::TestCase
  test "creates a private bounded conversation using server-side credentials" do
    captured = nil
    http = Object.new
    http.define_singleton_method(:request) do |req|
      captured = req
      response = Net::HTTPOK.new("1.1", "200", "OK")
      response.define_singleton_method(:body) do
        '{"conversation_id":"c1","conversation_url":"https://tavus.daily.co/c1","meeting_token":"meeting-secret","extra":"ignored"}'
      end
      response
    end
    Net::HTTP.stub(:start, ->(*args, **options, &block) { block.call(http) }) do
      conversation = TavusClient.new(api_key: " secret ").create_conversation(
        persona_id: "pal1", replica_id: "face1", context: "Practice fractions", name: "Algebra"
      )
      assert_equal %w[conversation_id conversation_url meeting_token], conversation.keys
    end
    assert_equal "secret", captured["x-api-key"]
    assert_nil captured["Authorization"]
    body = JSON.parse(captured.body)
    assert_equal "pal1", body["pal_id"]
    assert_equal "face1", body["face_id"]
    assert_equal "Practice fractions", body["conversational_context"]
    assert_equal true, body["require_auth"]
    assert_equal 1800, body.dig("properties", "max_call_duration")
    assert_equal 10, body.dig("properties", "participant_left_timeout")
    assert_not body.key?("callback_url")
  end

  test "verification does not start a paid conversation" do
    captured = nil
    http = Object.new
    http.define_singleton_method(:request) do |req|
      captured = req
      response = Net::HTTPOK.new("1.1", "200", "OK")
      # A bare response raises IOError on #body because it was never read from a socket.
      response.define_singleton_method(:body) { '{"pal_id":"pal/1"}' }
      response
    end
    Net::HTTP.stub(:start, ->(*args, **options, &block) { block.call(http) }) do
      assert TavusClient.new(api_key: "key").verify_persona!("pal/1")
    end
    assert_instance_of Net::HTTP::Get, captured
    assert_equal "/v2/pals/pal%2F1", captured.path
  end

  test "rejects missing credentials and malformed conversation responses" do
    assert_raises(TavusClient::Error) { TavusClient.new(api_key: " ") }
    client = TavusClient.new(api_key: "key")
    [ "not json", "[]", '{"conversation_id":"c1"}' ].each do |body|
      client.stub(:request, body) do
        assert_raises(TavusClient::Error) { client.create_conversation(persona_id: "pal1") }
      end
    end
  end

  test "provider errors do not expose response bodies" do
    response = Net::HTTPBadRequest.new("1.1", "400", "Bad Request")
    response.define_singleton_method(:body) { "secret-key" }
    Net::HTTP.stub(:start, ->(*) { response }) do
      error = assert_raises(TavusClient::Error) do
        TavusClient.new(api_key: "key").create_conversation(persona_id: "pal1")
      end
      assert_equal "Tavus API error 400", error.message
    end
  end
end
