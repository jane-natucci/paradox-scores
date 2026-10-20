# Your own page, behind the Steam sign-in (the profile-URL login only looks a profile
# up, so it can't gate anything personal).
class CockpitController < ApplicationController
  RESULTS_LIMIT = 50

  before_action { require_steam_sign_in!(cockpit_path, "Sign in through Steam to open your cockpit.") }

  def show
    @user = verified_user
    return unless @user

    @results = Result.current_scoring.where(steam_id: @user.steam_id, game: @user.game).order(created_at: :desc).limit(RESULTS_LIMIT).to_a
    @per = UnlockPace::PERIODS.key?(params[:per]) ? params[:per] : "week"
    @pace = UnlockPace.for(@user, per: @per)
    @feed_kind = FollowingFeed::KINDS.include?(params[:feed]) ? params[:feed] : "all"
    @following = @user.followed_users.order(:display_name).to_a
    @feed = FollowingFeed.for(@user, kind: @feed_kind)
    @tracked = @user.tracked_achievements.includes(:achievement)
    @unlocked_at = @user.user_achievements.where(achievement_id: @tracked.map(&:achievement_id)).pluck(:achievement_id, :unlocked_at).to_h
  end
end
