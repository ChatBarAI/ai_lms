require "test_helper"

class CbaiClientTest < ActiveSupport::TestCase
  test "extracts the dashboard name and tolerates older responses" do
    assert_equal "Algebra tutor", CbaiClient.name_from_details({ "business_name" => " Algebra tutor ", "name" => "Other" })
    assert_equal "Demo", CbaiClient.name_from_details({ "name" => "Demo" })
    assert_nil CbaiClient.name_from_details({ "token" => "token" })
    assert_nil CbaiClient.name_from_details(nil)
  end

  test "details converts connection failures into client errors" do
    client = CbaiClient.new(api_key: "key")
    client.stub(:get, ->(*) { raise Net::ReadTimeout }) do
      error = assert_raises(CbaiClient::Error) { client.details }
      assert_includes error.message, "ChatBar AI didn't respond in time"
    end
    client.stub(:get, ->(*) { raise Errno::ECONNREFUSED }) do
      error = assert_raises(CbaiClient::Error) { client.details }
      assert_includes error.message, "this server couldn't connect to dashboard.chatbar-ai.com"
    end
  end

  test "constructor rejects blank api key" do
    assert_raises(CbaiClient::Error) { CbaiClient.new(api_key: "") }
    assert_raises(CbaiClient::Error) { CbaiClient.new(api_key: nil) }
    assert_raises(CbaiClient::Error) { CbaiClient.new(api_key: "   ") }
  end

  test "build_uri accepts the default allowlisted host" do
    client = CbaiClient.new(api_key: "key")
    uri = client.send(:build_uri, "/api/cbai/recordings")
    assert_equal "dashboard.chatbar-ai.com", uri.host
    assert_equal "/api/cbai/recordings", uri.path
  end

  test "build_uri accepts overridden base_url for local testing" do
    # Override is permitted intentionally so dev/test can target a local server.
    client = CbaiClient.new(api_key: "key", base_url: "http://localhost:9999")
    uri = client.send(:build_uri, "/api/cbai/recordings")
    assert_equal "localhost", uri.host
  end

  test "details parses json response" do
    client = CbaiClient.new(api_key: "key")

    client.stub(:get, '{"token":"tok_details","name":"Demo"}') do
      details = client.details
      assert_equal "tok_details", details["token"]
      assert_equal "Demo", details["name"]
    end
  end

  test "create_task uses the recordings base URL" do
    client = CbaiClient.new(api_key: "key")
    uri = client.send(:build_uri, "/api/cbai/tasks")
    assert_equal "dashboard.chatbar-ai.com", uri.host
    assert_equal "/api/cbai/tasks", uri.path
  end

  test "create_task posts and parses response" do
    client = CbaiClient.new(api_key: "key")
    client.stub(:post_json, '{"id":12345,"status":"launched"}') do
      response = client.create_task(payload: { name: "n" })
      assert_equal 12345, response["id"]
      assert_equal "launched", response["status"]
    end
  end

  test "score_answer returns integer 1..10 from query response" do
    client = CbaiClient.new(api_key: "key")
    stub_body = '{"answer":"7","search_results":[]}'
    client.stub(:post_json, stub_body) do
      score = client.score_answer(question: "Who?", student_answer: "Bob", expected_answer: "Alice")
      assert_equal 7, score
    end
  end

  test "score_answer raises on out-of-range answer" do
    client = CbaiClient.new(api_key: "key")
    stub_body = '{"answer":"99","search_results":[]}'
    client.stub(:post_json, stub_body) do
      assert_raises(CbaiClient::Error) do
        client.score_answer(question: "Q", student_answer: "A", expected_answer: "E")
      end
    end
  end

  test "score_answer raises on non-numeric answer" do
    client = CbaiClient.new(api_key: "key")
    stub_body = '{"answer":"great job!","search_results":[]}'
    client.stub(:post_json, stub_body) do
      assert_raises(CbaiClient::Error) do
        client.score_answer(question: "Q", student_answer: "A", expected_answer: "E")
      end
    end
  end

  def stub_http_response(klass, code, body)
    res = klass.new("1.1", code, "x")
    res.instance_variable_set(:@body, body)
    res.instance_variable_set(:@read, true)
    http = Object.new
    http.define_singleton_method(:request) { |_req| res }
    Net::HTTP.stub(:start, ->(*_args, **_kw, &blk) { blk.call(http) }) { yield }
  end

  test "create_task surfaces the JSON error text from a 422" do
    client = CbaiClient.new(api_key: "key")
    body = '{"error":"selection_model and summary_model are required. Provide them in the request or set defaults on the CBAI."}'
    stub_http_response(Net::HTTPUnprocessableEntity, "422", body) do
      error = assert_raises(CbaiClient::Error) { client.create_task(payload: { name: "n" }) }
      assert_equal "CBAI API error 422: selection_model and summary_model are required. Provide them in the request or set defaults on the CBAI.", error.message
    end
  end

  test "create_task joins an errors array from a 422" do
    client = CbaiClient.new(api_key: "key")
    stub_http_response(Net::HTTPUnprocessableEntity, "422", '{"errors":["Task saved but launch failed: Cannot run task because cbai is not running or server is not set"],"id":9}') do
      error = assert_raises(CbaiClient::Error) { client.create_task(payload: { name: "n" }) }
      assert_equal "CBAI API error 422: Task saved but launch failed: Cannot run task because cbai is not running or server is not set", error.message
    end
  end

  test "non-JSON error bodies are passed through" do
    client = CbaiClient.new(api_key: "key")
    stub_http_response(Net::HTTPBadGateway, "502", "<html>Bad gateway</html>") do
      error = assert_raises(CbaiClient::Error) { client.create_task(payload: { name: "n" }) }
      assert_equal "CBAI API error 502: <html>Bad gateway</html>", error.message
    end
  end

  test "error bodies with a non-string error field fall back to the raw body" do
    client = CbaiClient.new(api_key: "key")
    stub_http_response(Net::HTTPUnprocessableEntity, "422", '{"error":{"message":"x"}}') do
      error = assert_raises(CbaiClient::Error) { client.create_task(payload: { name: "n" }) }
      assert_equal 'CBAI API error 422: {"error":{"message":"x"}}', error.message
    end
  end
end
