class SessionsController < ApplicationController
  include SteamRetryable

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
    user.last_seen_at = Time.current
    user.save!

    with_steam_retry { SyncUserSteamAchievements.call(user) }
    RecommendNextAchievements.call(user, client_ip: client_ip)
    session[:user_id] = user.id

    result = Result.snapshot_or_reuse(user)
    NotifyNewResultWorker.enqueue_for(result, owner_steam_ids: OWNER_STEAM_IDS)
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

  def extract_steam_id(raw_value)
    return if raw_value.blank?

    value = raw_value.strip

    return value if value.match?(/\A\d{17}\z/)

    if (match = value.match(%r{\Ahttps?://steamcommunity\.com/profiles/(\d{17})/?(?:\?.*)?\z}i))
      return match[1]
    end

    if (match = value.match(%r{\Ahttps?://steamcommunity\.com/id/([^/?#]+)/?(?:\?.*)?\z}i))
      with_steam_retry(rescuing: SteamRetryable::DEFAULT_RESCUE + [ Steam::SteamError ]) do
        Steam::User.vanity_to_steamid(match[1])
      end
    end
  end
end
