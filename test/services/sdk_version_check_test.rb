require "test_helper"

class SdkVersionCheckTest < ActiveSupport::TestCase
  FakeHttp = Struct.new(:response) do
    attr_reader :request
    def request(req = nil)
      return @request if req.nil?
      @request = req
      response
    end
  end

  def check_with(response)
    http = FakeHttp.new(response)
    result = Net::HTTP.stub(:start, ->(*, **, &block) { block.call(http) }) do
      SdkVersionCheck.call("@anam-ai/js-sdk", "4.29.3")
    end
    [ result, http.request ]
  end

  test "found version is ok and the scoped package name is escaped" do
    result, request = check_with(Net::HTTPOK.new("1.1", "200", "OK"))
    assert_equal :ok, result
    assert_equal "/@anam-ai%2Fjs-sdk/4.29.3", request.path
  end

  test "unknown version is missing" do
    assert_equal :missing, check_with(Net::HTTPNotFound.new("1.1", "404", "Not Found")).first
  end

  test "other responses and network errors are unreachable" do
    assert_equal :unreachable, check_with(Net::HTTPServiceUnavailable.new("1.1", "503", "Unavailable")).first
    result = Net::HTTP.stub(:start, ->(*, **) { raise Errno::ECONNREFUSED }) do
      SdkVersionCheck.call("@anam-ai/js-sdk", "4.29.3")
    end
    assert_equal :unreachable, result
  end
end
