module SteamRetryable
  extend ActiveSupport::Concern

  # A raw network hiccup (SSL connection reset, etc.), distinct from
  # Steam's own API-level error classes below -- the steam-api gem's HTTP
  # calls go through Faraday, and a mid-request connection reset surfaces
  # as Faraday::ConnectionFailed rather than any Steam:: exception, so
  # without this it was never being retried at all. Reported live on
  # eu4.jane.berlin via Sentry: a login crashed with an unhandled
  # Faraday::ConnectionFailed (wrapping Errno::ECONNRESET) from inside
  # this very retry helper's own vanity-URL resolution call. Not tied to
  # any Steam-specific business logic (unlike SteamError below), so it
  # belongs in the default list.
  DEFAULT_RESCUE = [ Steam::JSONError, Steam::UnavailableError, Faraday::ConnectionFailed ].freeze

  private

  # Under load, Steam's API (fronted by Akamai) occasionally hard-denies a
  # request with a non-JSON "Access Denied" page instead of the real
  # response -- the steam-api gem surfaces that as Steam::JSONError (its
  # response parser can't find the key it expected in the fallback error
  # hash it substitutes). This is usually a transient, few-second edge
  # throttle rather than a sustained block, so a couple of short retries
  # clears most of them rather than showing every affected visitor an error.
  #
  # Steam::SteamError is NOT in the default rescue list, unlike JSONError/
  # UnavailableError: it's raised by any steam-api call that goes through
  # check_success, and that covers two genuinely different situations --
  # vanity_to_steamid raising it is a real transient edge deny, but
  # player_achievements raising it means the profile's "Game details"
  # privacy setting isn't Public (Steam returns HTTP 403 + success:false)
  # -- a permanent condition retrying can never fix. So callers opt in to
  # retrying SteamError explicitly (see SessionsController#extract_steam_id)
  # rather than it being a blanket default.
  def with_steam_retry(attempts: 5, rescuing: DEFAULT_RESCUE)
    attempts.times do |attempt|
      return yield
    rescue *rescuing
      raise if attempt == attempts - 1
      sleep(1.5 * (attempt + 1))
    end
  end
end
