require "net/http"
require "json"

# Sends a push notification to my phone through ntfy (https://ntfy.sh). The same
# service as in the jane-berlin app, and the same topic, so one subscription on
# the phone covers both. Anyone who learns the topic name can read it, so
# messages carry only generic text: no names, titles or links.
#
# NTFY_TOPIC wins; the credentials' ntfy.topic is used in production only, so a
# development or test run can never send a real notification to my phone.
module Ntfy
  class Error < StandardError; end

  DEFAULT_SERVER = "https://ntfy.sh".freeze

  def self.topic
    ENV["NTFY_TOPIC"].presence || (Rails.application.credentials.dig(:ntfy, :topic).presence if Rails.env.production?)
  end

  def self.configured? = topic.present?

  def self.server = ENV["NTFY_SERVER"].presence || DEFAULT_SERVER

  def self.publish(title:, message:, http_post: nil)
    raise Error, "ntfy isn't configured (no topic)" unless configured?

    body = { topic: topic, title: title, message: message, priority: 3 }.to_json
    status = (http_post || method(:default_post)).call(server, body)
    raise Error, "ntfy answered HTTP #{status}" unless (200..299).cover?(status)

    true
  end

  # Errors never include the request body or URL: they carry the topic.
  def self.default_post(server, body)
    uri = URI(server)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 15) do |http|
      http.post("/", body, "Content-Type" => "application/json")
    end
    response.code.to_i
  rescue SocketError, Timeout::Error, SystemCallError, OpenSSL::SSL::SSLError => error
    raise Error, "ntfy unreachable: #{error.class}"
  end
end
