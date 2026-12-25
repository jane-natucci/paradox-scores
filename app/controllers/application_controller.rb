class ApplicationController < ActionController::Base
  include ForwardsPageViews
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  before_action :set_current_game!
  before_action :redirect_to_game_host

  helper_method :current_user, :current_game, :current_user_owns_result?, :news_unread?, :verified_steam, :verified_steam?, :verified_user, :owner?

  private

  # The subdomain is the whole routing mechanism for this umbrella app --
  # request.subdomain works with zero extra config against a 2-label
  # domain like jane.berlin (Rails' default tld_length: 1 treats the last
  # label as the TLD, same shape as www.example.com). Outside production,
  # where there's no real subdomain unless you use something like
  # vic3.lvh.me, DEV_DEFAULT_GAME lets plain localhost (or a bare test
  # request) still boot.
  # Old addresses (scores.victoria3.net ...) are found by their host first, since their subdomain isn't the slug.
  def set_current_game!
    Current.game = Game.find_by_host(request.host) and return

    slug = request.subdomain.presence || (Rails.env.production? ? nil : ENV.fetch("DEV_DEFAULT_GAME", "vic3"))
    Current.game = Game.find_by_subdomain(slug) or raise ActionController::RoutingError, "Unknown game: #{slug.inspect}"
  end

  # An old address (vic3.jane.berlin, scores.victoria3.net) forwards to the game's own (vic3.pdxscore.com),
  # keeping the path and query. 308 for anything but GET and HEAD, so a form post
  # stays a post. Production only: tests and development use made-up hosts.
  def redirect_to_game_host
    return unless Rails.env.production?

    host = Game.host(current_game)
    return if request.host == host

    status = request.get? || request.head? ? :moved_permanently : :permanent_redirect
    redirect_to "https://#{host}#{request.fullpath}", allow_other_host: true, status: status
  end

  def current_game
    Current.game
  end

  # Signed in through Steam itself (see SteamLoginsController), which proves who
  # you are -- unlike current_user, the profile-URL "login", which only looks a
  # profile up. Needed to give a news post a thumbs-up or comment on it.
  # { "id" => "7656...", "name" => "...", "avatar" => "https://..." } or nil.
  def verified_steam
    session[:verified_steam].presence
  end

  def verified_steam?
    verified_steam.present?
  end

  # Me: may delete any comment. OWNER_STEAM_IDS is a comma-separated list.
  OWNER_STEAM_IDS = ENV.fetch("OWNER_STEAM_IDS", "76561199079570785").split(",").map(&:strip).freeze

  def owner?
    verified_steam? && OWNER_STEAM_IDS.include?(verified_steam["id"])
  end

  # ForwardsPageViews: each game is its own row in the visits report, and my own views are left out.
  def page_view_site = current_game[:slug]
  def own_page_view? = owner?

  def require_verified_steam!
    # The news likes and comments: send them back to that post.
    back = params[:news_id] ? news_path(params[:news_id]) : news_index_path
    require_steam_sign_in!(back, "Sign in through Steam to like or comment.")
  end

  # Turbo fetches a link's page when the pointer hovers over it, and browsers may do the same, before
  # anybody has clicked. Those requests say so.
  def prefetch_request?
    request.headers["X-Sec-Purpose"].to_s == "prefetch" || request.headers["Sec-Purpose"].to_s.start_with?("prefetch")
  end

  def require_steam_sign_in!(back, message)
    return if verified_steam?
    # A visitor who only hovered must not be sent away with "Sign in through Steam to ..." waiting on the
    # next page they open (the message is kept in the session): decline the prefetch, say nothing.
    return head(:no_content) if prefetch_request?

    redirect_to steam_login_path(return_to: back), alert: message, status: :see_other
  end

  # The signed-in Steam account's own row for the game being viewed, if they've ever
  # calculated a score here.
  def verified_user
    return unless verified_steam?

    @verified_user ||= User.find_by(game: current_game[:slug], steam_id: verified_steam["id"])
  end

  def current_user
    @current_user ||= User.find_by(id: session[:user_id], game: current_game[:slug]) if session[:user_id]
  end

  # Results are public/shareable (see Result's class comment), but actions
  # that mutate a result on the requester's behalf -- "suggest something
  # harder" and "request recalculation" -- should only ever be triggerable
  # by the person the result belongs to, not any visitor who opens the link.
  #
  # Two levels, because pasting a profile URL only *claims* an identity:
  # - current_user_owns_result? is for what to SHOW (buttons, the bug-report
  #   link): the claimed profile login or a verified Steam sign-in.
  # - verified_owns_result? is what an ACTION requires: Steam itself said so.
  #
  # The game check matters on its own, not just as a belt-and-braces
  # extra: the same real Steam account has a separate User row per game
  # (see User's uniqueness on [game, steam_id]), so the same person could
  # otherwise trigger these against, say, an eu4 result while browsing on
  # vic3.jane.berlin -- nothing else confirms the RESULT is this game's.
  def current_user_owns_result?(result)
    return false unless result.game == current_game[:slug]

    (current_user && current_user.steam_id == result.steam_id) || verified_owns_result?(result)
  end

  def verified_owns_result?(result)
    verified_steam? && verified_steam["id"] == result.steam_id && result.game == current_game[:slug]
  end

  # For actions on a result: sends you to Steam's sign-in (and back to the result)
  # if you haven't signed in, and away if you're signed in as somebody else.
  # False means a redirect has already been issued.
  def require_verified_owner!(result)
    unless verified_steam?
      redirect_to steam_login_path(return_to: result_path(result)), alert: "Sign in through Steam to do that.", status: :see_other
      return false
    end
    return true if verified_owns_result?(result)

    redirect_to result_path(result), alert: "Only the player this result belongs to can do that.", status: :see_other
    false
  end

  # The red dot on the News link. Only the newest post ever counts as
  # unread -- everything before it is treated as already read, so a first
  # visit shows one new post, not a backlog. There are no real accounts,
  # so a cookie remembers the newest post seen, on .pdxscore.com so that
  # reading it on one game's site clears the dot on the others too.
  NEWS_SEEN_COOKIE = :paradox_news_seen

  def news_unread?
    latest = NewsPost.latest
    latest.present? && cookies[NEWS_SEEN_COOKIE].to_i != latest.id
  end

  def mark_news_read
    latest = NewsPost.latest or return
    cookies[NEWS_SEEN_COOKIE] = { value: latest.id.to_s, expires: 2.years, domain: :all, same_site: :lax }
  end

  # CloudFront's "Managed-AllViewer" origin request policy forwards this
  # header with the real client IP:port — request.remote_ip can't be
  # trusted here since CloudFront (not the real client) is what actually
  # connects to the ECS origin.
  def client_ip
    viewer_address = request.headers["CloudFront-Viewer-Address"]
    return request.remote_ip if viewer_address.blank?

    viewer_address.delete_prefix("[").sub(/\]?:\d+\z/, "")
  end
end
