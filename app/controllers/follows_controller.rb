# Following a player puts their unlocks and calculations in your cockpit timeline.
# Needs the verified Steam sign-in and a calculated score in this game.
class FollowsController < ApplicationController
  before_action { require_steam_sign_in!(profile_path(params[:profile_id]), "Sign in through Steam to follow players.") }
  before_action :require_calculated_user

  def create
    follow = verified_user.follows.new(followed: profile_user)
    if follow.save
      redirect_to back_path, notice: "Following #{profile_user.display_name}.", status: :see_other
    else
      redirect_to back_path, alert: follow.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def destroy
    verified_user.follows.where(followed: profile_user).destroy_all
    redirect_to back_path, notice: "Unfollowed #{profile_user.display_name}.", status: :see_other
  end

  private

  def profile_user
    @profile_user ||= User.find_by!(id: params[:profile_id], game: current_game[:slug])
  end

  def require_calculated_user
    return if verified_user

    redirect_to root_path, alert: "Calculate your score first, then you can follow players.", status: :see_other
  end

  def back_path
    params[:from] == "cockpit" ? cockpit_path : profile_path(profile_user)
  end
end
