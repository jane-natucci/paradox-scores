class SessionsController < ApplicationController
  def create
    steam_id = extract_steam_id(params[:profile_url].to_s)

    if steam_id.blank?
      flash[:alert] = "Enter a valid Steam profile URL, vanity URL, or SteamID64."
      return redirect_to root_path
    end

    summary = with_steam_retry { Steam::User.summary(steam_id) }

    unless summary
      flash[:alert] = "Could not load that Steam profile."
      return redirect_to root_path
    end

    user = User.find_or_initialize_by(steam_id: steam_id, game: current_game[:slug])
    user.display_name = summary["personaname"]
    user.avatar_url = summary["avatarfull"].presence || summary["avatarmedium"].presence || summary["avatar"]
    user.save!

    with_steam_retry { SyncUserSteamAchievements.call(user) }
    RecommendNextAchievements.call(user, client_ip: client_ip)
    session[:user_id] = user.id

    result = Result.snapshot(user)
    redirect_to result_path(result)
  rescue Steam::SteamError
    # GetPlayerAchievements raises this (via check_success) whenever the
    # profile's "Game details" privacy setting isn't Public -- Steam
    # returns HTTP 403 + success:false, not a transient failure, so
    # with_steam_retry deliberately doesn't retry it here (see below).
    # Confirmed live via Sentry: real players hitting this repeatedly.
    flash[:alert] = "Could not load that profile: its Steam \"Game details\" privacy " \
                     "setting isn't Public. Go to your Steam profile -> Edit Profile -> " \
                     "Privacy Settings and set Game details to Public, then try again."
    redirect_to root_path
  rescue StandardError => error
    # Explicitly captured because this is rescued here rather than left to
    # bubble up -- Sentry's Rails integration only auto-reports unhandled
    # exceptions, and a caught-and-redirected error like this one would
    # otherwise vanish with nothing but a generic flash message, no record
    # of what actually failed (steam-api's error classes in particular all
    # carry a real signal worth seeing: JSONError/UnavailableError/SteamError).
    Sentry.capture_exception(error)
    flash[:alert] = "Could not load that profile: #{error.message}"
    redirect_to root_path
  end

  def destroy
    session.delete(:user_id)
    redirect_to root_path
  end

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
  # vanity_to_steamid raising it is a real transient edge deny (confirmed
  # live: a real vanity URL that failed once resolved cleanly moments later
  # with no retry needed), but player_achievements raising it means the
  # profile's "Game details" privacy setting isn't Public (Steam returns
  # HTTP 403 + success:false) -- a permanent condition retrying can never
  # fix. Confirmed live via Sentry after the first version of this method
  # retried SteamError unconditionally: real players were eating 16-22s of
  # pure wasted latency on every login attempt because of this. So callers
  # opt in to retrying SteamError explicitly (see extract_steam_id) rather
  # than it being a blanket default.
  #
  # Bumped 3 -> 5 attempts after confirming live (production logs, Sep 4
  # ~17:20 UTC) that the denial rate under real traffic is high enough
  # that 3 attempts still failed for ~75% of logins in a 20-minute window
  # -- not the "occasional blip" this was first tuned for, an elevated
  # sustained rate. More attempts costs a genuinely-broken lookup a few
  # more seconds before giving up; worth it for the success-rate gain.
  def with_steam_retry(attempts: 5, rescuing: [ Steam::JSONError, Steam::UnavailableError ])
    attempts.times do |attempt|
      return yield
    rescue *rescuing
      raise if attempt == attempts - 1
      sleep(1.5 * (attempt + 1))
    end
  end

  def extract_steam_id(raw_value)
    return if raw_value.blank?

    value = raw_value.strip

    return value if value.match?(/\A\d{17}\z/)

    if (match = value.match(%r{\Ahttps?://steamcommunity\.com/profiles/(\d{17})/?(?:\?.*)?\z}i))
      return match[1]
    end

    if (match = value.match(%r{\Ahttps?://steamcommunity\.com/id/([^/?#]+)/?(?:\?.*)?\z}i))
      with_steam_retry(rescuing: [ Steam::JSONError, Steam::UnavailableError, Steam::SteamError ]) do
        Steam::User.vanity_to_steamid(match[1])
      end
    end
  end
end
