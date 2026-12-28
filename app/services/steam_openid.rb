require "net/http"

# Copied from the jane-berlin app (which copied it from achievements): same
# service, separate Rails apps. Used by SteamLoginsController.
#
# Minimal Steam OpenID 2.0 sign-in: redirect the user to Steam, then verify
# the signed response they're redirected back with by posting it straight
# back to Steam ("check_authentication") -- this is what actually proves the
# callback wasn't forged, unlike just trusting the returned steamid.
# https://partner.steamgames.com/doc/features/auth#website
class SteamOpenid
  PROVIDER_URL = "https://steamcommunity.com/openid/login"
  NAMESPACE = "http://specs.openid.net/auth/2.0"
  # The parts of the answer I rely on. Steam always signs them; an answer whose
  # signature doesn't cover them proves nothing about who signed in.
  SIGNED_FIELDS = %w[claimed_id return_to response_nonce].freeze
  CLAIMED_ID_PATTERN = %r{\Ahttps://steamcommunity\.com/openid/id/(\d{17})\z}
  # Steam's website blocked the server's address on 2026-12-27, so in production the check goes through this
  # Lambda (terraform-cloud's main/steam_openid_check.tf), which asks Steam from its own address and answers
  # {"valid": true or false}. The server calls it with its own AWS role.
  LAMBDA = "steam-openid-check"
  REGION = "eu-central-1"

  def self.through_lambda? = Rails.env.production?

  def self.lambda_client
    @lambda_client ||= Aws::Lambda::Client.new(region: REGION)
  end

  def self.authorize_url(return_to:, realm:)
    params = {
      "openid.ns" => NAMESPACE,
      "openid.mode" => "checkid_setup",
      "openid.return_to" => return_to,
      "openid.realm" => realm,
      "openid.identity" => "http://specs.openid.net/auth/2.0/identifier_select",
      "openid.claimed_id" => "http://specs.openid.net/auth/2.0/identifier_select"
    }
    "#{PROVIDER_URL}?#{params.to_query}"
  end

  # Returns the verified steamid64 from a Steam OpenID callback's query
  # params, or nil if the claimed identity is malformed or Steam says the
  # signature doesn't check out.
  def self.verify_steam_id(callback_params)
    new(callback_params).verify_steam_id
  end

  def initialize(callback_params)
    @callback_params = callback_params
  end

  def verify_steam_id
    match = CLAIMED_ID_PATTERN.match(callback_params["openid.claimed_id"].to_s)
    return unless match
    return unless signed_fields_present?
    return unless verified_with_steam?

    match[1]
  end

  private

  attr_reader :callback_params

  def signed_fields_present?
    (SIGNED_FIELDS - callback_params["openid.signed"].to_s.split(",")).empty?
  end

  def verified_with_steam?
    self.class.through_lambda? ? verified_through_lambda? : verified_directly?
  end

  def verified_through_lambda?
    answer = self.class.lambda_client.invoke(function_name: LAMBDA, payload: { params: verification_params }.to_json)
    JSON.parse(answer.payload.read)["valid"] == true
  rescue StandardError => e
    Rails.logger.warn("Steam sign-in check through #{LAMBDA} failed: #{e.class}: #{e.message}")
    false
  end

  # Steam answers in lines of "key:value". The whole line has to match, so text
  # that merely contains it somewhere doesn't count. The Lambda checks the same way.
  def verified_directly?
    response = Net::HTTP.post_form(URI(PROVIDER_URL), verification_params)
    response.is_a?(Net::HTTPSuccess) && response.body.lines(chomp: true).include?("is_valid:true")
  rescue StandardError
    false
  end

  def verification_params
    callback_params.to_h
                   .select { |key, _| key.to_s.start_with?("openid.") }
                   .merge("openid.mode" => "check_authentication", "openid.ns" => NAMESPACE)
  end
end
