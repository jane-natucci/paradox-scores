# "Your 2026 in EU4": a player's year (YearInReview) and their Paradox soulmates (Soulmates), at
# /results/:id/:year. Public like the result pages, so it can be shared.
class YearReviewsController < ApplicationController
  include ResultOfThisGame

  FIRST_YEAR = 2010

  def show
    year = params[:year].to_i
    raise ActionController::RoutingError, "No such year" unless year.between?(FIRST_YEAR, Date.current.year)

    result = find_result_of_this_game(params[:id]) or return
    # One page per player and year, always from their newest calculation: an old result's link
    # opens the newest one's page.
    latest = Result.current_scoring.where(game: result.game, steam_id: result.steam_id).order(created_at: :desc).first
    return redirect_to result_year_path(latest, year) if latest && latest != result

    @review = YearInReview.new(result, year)
    @soulmates = Soulmates.for(result)
  end
end
