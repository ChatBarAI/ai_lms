require "test_helper"

class TypesafeJevClientTest < ActiveSupport::TestCase
  Configuration = Data.define(:api_key, :base_url, :model, :marking_prompt)

  test "scores an answer via /v1/systemone and maps continuous score to 1..10" do
    configuration = Configuration.new(
      api_key: "jv_live_secret",
      base_url: "https://api.typesafe.ai/v1",
      model: "jev-1.16.0",
      marking_prompt: nil
    )

    response = build_http_response(
      Net::HTTPOK, "200", "OK",
      JSON.generate(
        id: "sys1_abc",
        model: "jev-1.16.0",
        answers: {
          correctness: {
            type: "score",
            score: 2.85,
            confidence: 0.91234,
            probabilities: { "0" => 0.0, "1" => 0.05, "2" => 0.20, "3" => 0.60, "4" => 0.15 }
          }
        },
        usage: { input_tokens: 110, output_tokens: 0 }
      )
    )

    captured_request = nil
    stub_http(response, ->(req) { captured_request = req }) do
      result = TypesafeJevClient.new(configuration).score_answer(
        question: "What is photosynthesis?",
        student_answer: "Plants turn sunlight into sugar.",
        expected_answer: "The process by which plants convert light energy into chemical energy (glucose)."
      )

      # 1 + (2.85 / 4.0) * 9 = 7.4125 -> 7
      assert_equal 7, result.score
      assert_equal 0.9123, result.confidence
      assert_equal "sys1_abc", result.request_id
      assert_equal 110, result.input_tokens
      assert_equal 0, result.output_tokens
    end

    assert_equal "/v1/systemone", captured_request.path
    assert_equal "Bearer jv_live_secret", captured_request["Authorization"]
    body = JSON.parse(captured_request.body)
    assert_equal "jev-1.16.0", body["model"]
    assert_equal "What is photosynthesis?", body.dig("state", "question")
    assert_equal "Plants turn sunlight into sugar.", body.dig("state", "student_answer")
    assert_equal "score", body.dig("questions", "correctness", "type")
    assert_equal 5, body.dig("questions", "correctness", "criteria").length
  end

  test "maps boundary scores 0.0 -> 1 and 4.0 -> 10" do
    configuration = Configuration.new(
      api_key: "jv_live_secret", base_url: "https://api.us.typesafe.ai/v1",
      model: "jev-latest", marking_prompt: "Custom rubric instructions"
    )

    { 0.0 => 1, 2.0 => 6, 4.0 => 10 }.each do |raw_score, expected|
      response = build_http_response(
        Net::HTTPOK, "200", "OK",
        JSON.generate(answers: { correctness: { type: "score", score: raw_score, confidence: 0.99 } })
      )

      stub_http(response) do
        result = TypesafeJevClient.new(configuration).score_answer(
          question: "Q", student_answer: "A", expected_answer: "E"
        )
        assert_equal expected, result.score
      end
    end
  end

  test "raises AiProviderClient::Error on HTTP 422 validation error" do
    configuration = Configuration.new(
      api_key: "jv_live_secret", base_url: "https://api.typesafe.ai/v1",
      model: "jev-latest", marking_prompt: nil
    )
    response = build_http_response(
      Net::HTTPUnprocessableEntity, "422", "Unprocessable Entity",
      JSON.generate(error: { message: "criteria exceeds max 10 levels" })
    )

    stub_http(response) do
      error = assert_raises(AiProviderClient::Error) do
        TypesafeJevClient.new(configuration).score_answer(
          question: "Q", student_answer: "A", expected_answer: "E"
        )
      end
      assert_includes error.message, "HTTP 422"
      assert_not_includes error.message, "criteria exceeds max 10 levels"
    end
  end

  test "refuses HTML design generation" do
    configuration = Configuration.new(
      api_key: "jv_live_secret", base_url: "https://api.typesafe.ai/v1",
      model: "jev-latest", marking_prompt: nil
    )

    error = assert_raises(AiProviderClient::Error) do
      TypesafeJevClient.new(configuration).generate(system_prompt: "x", user_prompt: "y")
    end
    assert_match(/System One/, error.message)
  end

  test "handles a string error without exposing provider text" do
    config = Configuration.new(api_key: "key", base_url: "https://api.typesafe.ai/v1", model: "jev-latest", marking_prompt: nil)
    response = build_http_response(Net::HTTPUnauthorized, "401", "Unauthorized", JSON.generate(error: "private token"))
    response["x-request-id"] = "req_123"

    stub_http(response) do
      error = assert_raises(AiProviderClient::Error) do
        TypesafeJevClient.new(config).score_answer(question: "Q", student_answer: "A", expected_answer: "E")
      end
      assert_equal "AI provider returned HTTP 401 (request req_123)", error.message
    end
  end

  private

  def build_http_response(klass, code, message, body)
    response = klass.new("1.1", code, message)
    response.body = body
    response.instance_variable_set(:@read, true)
    response
  end

  def stub_http(response, on_request = nil, &block)
    http = Object.new
    http.define_singleton_method(:request) do |request|
      on_request&.call(request)
      response
    end
    Net::HTTP.stub(:start, ->(*_args, &b) { b.call(http) }, &block)
  end
end
