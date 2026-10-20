# "Sign in through Steam": Steam's own OpenID, which -- unlike pasting a profile URL
# (SessionsController) -- proves who you are. Only used to like and comment on news
# posts. Nothing is stored beyond the signed session cookie and what you write.
class SteamLoginsController < ApplicationController
  def new
    session[:steam_return_to] = safe_local_path(params[:return_to])
    redirect_to SteamOpenid.authorize_url(return_to: callback_url, realm: realm), allow_other_host: true
  end

  # Steam sends people back here, signed. Only Steam itself saying the signature is
  # good (see SteamOpenid) counts, not the steam id in the URL.
  def callback
    steam_id = valid_return? ? SteamOpenid.verify_steam_id(request.query_parameters) : nil
    return redirect_to(news_index_path, alert: "Steam didn't confirm that sign-in. Try again.") unless steam_id

    name, avatar = persona(steam_id)
    return_to = session[:steam_return_to]
    profile_login = session[:user_id]
    reset_session # a fresh session on sign-in, so a planted session id can't be reused
    session[:user_id] = profile_login if profile_login
    session[:verified_steam] = { "id" => steam_id, "name" => name, "avatar" => avatar }
    redirect_to(safe_local_path(return_to) || news_index_path, notice: "Signed in as #{name}.")
  end

  def destroy
    session.delete(:verified_steam)
    redirect_to news_index_path, notice: "Signed out.", status: :see_other
  end

  private

  def realm
    Rails.env.production? ? "https://#{request.host}" : request.base_url
  end

  def callback_url
    "#{realm}#{steam_callback_path}"
  end

  # A genuine callback comes back to the address we asked for.
  def valid_return?
    request.query_parameters["openid.return_to"] == callback_url
  end

  # Only ever redirect to a path on this site.
  def safe_local_path(path)
    path if path.to_s.start_with?("/") && !path.to_s.start_with?("//")
  end

  # The player's Steam name and avatar, for showing next to their comments.
  def persona(steam_id)
    summary = Steam::User.summary(steam_id)
    avatar = summary["avatarfull"].presence || summary["avatarmedium"].presence
    [ summary["personaname"].to_s.strip.first(60).presence || "Steam user", (avatar if avatar.to_s.match?(NewsComment::AVATAR_HOST)) ]
  rescue StandardError
    [ "Steam user", nil ]
  end
end
