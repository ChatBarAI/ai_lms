require "net/http"
require "uri"

# Confirms an npm package version exists before an admin points the avatar tutors at it.
class SdkVersionCheck
  REGISTRY_URL = "https://registry.npmjs.org".freeze
  TIMEOUT = 5

  # Returns :ok, :missing (npm has no such version) or :unreachable (couldn't ask npm).
  def self.call(package, version)
    uri = URI("#{REGISTRY_URL}/#{package.sub("/", "%2F")}/#{URI.encode_uri_component(version)}")
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
      http.request(Net::HTTP::Get.new(uri, "Accept" => "application/vnd.npm.install-v1+json"))
    end

    case response
    when Net::HTTPSuccess then :ok
    when Net::HTTPNotFound then :missing
    else :unreachable
    end
  rescue StandardError => e
    Rails.logger.warn("[ai-lms] npm version check failed for #{package}@#{version}: #{e.class}: #{e.message}")
    :unreachable
  end
end
