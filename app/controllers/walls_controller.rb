# The owner's toggle on their own Achievement Wall: every achievement or
# unlocked only. Saved on the user, so every visitor sees their choice.
class WallsController < ApplicationController
  before_action { require_steam_sign_in!(profile_path(params[:profile_id]), "Sign in through Steam to change your wall.") }

  def update
    profile_user = User.find_by!(id: params[:profile_id], game: current_game[:slug])
    raise ActiveRecord::RecordNotFound unless profile_user == verified_user

    profile_user.update!(wall_unlocked_only: params[:show] == "unlocked")
    redirect_to profile_path(profile_user, anchor: "achievement-wall"), status: :see_other
  end
end
