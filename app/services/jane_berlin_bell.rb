require "net/http"
require "json"

# Adds an entry to the notification bell on jane.berlin (the jane-berlin app's
# ScoreResultNotificationsController). Unlike Ntfy, the bell is private to me, so
# an entry can name the player and link to their result page.
#
# Authorised by a token shared with jane-berlin (SCORE_BELL_TOKEN on both sides),
# sent in X-Bell-Token. Without a token nothing is sent, so development and test
# runs never reach the real bell.
module JaneBerlinBell
  class Error < StandardError; end

  DEFAULT_URL = "https://jane.berlin/home/notifications/score_results".freeze

  def self.token = ENV["SCORE_BELL_TOKEN"].presence

  def self.configured? = token.present?

  def self.url = ENV["JANE_BERLIN_BELL_URL"].presence || DEFAULT_URL

  def self.ring(game:, player:, score:, tier:, result_url:, source: "calculated", http_post: nil)
    raise Error, "the jane.berlin bell isn't configured (no token)" unless configured?

    body = { game:, player:, score:, tier:, url: result_url, source: }.to_json
    status = (http_post || method(:default_post)).call(url, body, token)
    raise Error, "the jane.berlin bell answered HTTP #{status}" unless (200..299).cover?(status)

    true
  end

  # Errors never include the token.
  def self.default_post(url, body, token)
    uri = URI(url)
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 15) do |http|
      http.post(uri.path, body, "Content-Type" => "application/json", "X-Bell-Token" => token)
    end
    response.code.to_i
  end
end
