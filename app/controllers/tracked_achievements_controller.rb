class TrackedAchievementsController < ApplicationController
  before_action { require_steam_sign_in!(achievement_path(params[:achievement_id]), "Sign in through Steam to track achievements.") }
  before_action :require_calculated_user

  def create
    tracked = verified_user.tracked_achievements.new(achievement: achievement)
    if tracked.save
      redirect_to back_path, notice: "Tracking #{achievement.name}.", status: :see_other
    else
      redirect_to back_path, alert: tracked.errors.full_messages.to_sentence, status: :see_other
    end
  end

  def destroy
    verified_user.tracked_achievements.where(achievement: achievement).destroy_all
    redirect_to back_path, notice: "Stopped tracking #{achievement.name}.", status: :see_other
  end

  private

  def achievement
    @achievement ||= Achievement.where(game: current_game[:slug]).find(params[:achievement_id])
  end

  # Only players who've calculated a score in this game have a profile to show it on.
  def require_calculated_user
    return if verified_user

    redirect_to root_path, alert: "Calculate your score first, then you can track achievements.", status: :see_other
  end

  def back_path
    params[:from] == "cockpit" ? cockpit_path : achievement_path(achievement)
  end
end
