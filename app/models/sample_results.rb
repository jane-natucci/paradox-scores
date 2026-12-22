# Example results shown in a small carousel (home/_sample_results): what a player gets for pasting their profile.
# Each is someone's latest result, and only one with recommendations: one without them (an old bug) would make a
# poor example, and so would a player with no picture of their own (Steam's default question mark).
# The players are picked by hand (Game::FEATURED_PLAYERS). A game without picks shows its top scorers.
module SampleResults
  SIZE = 3
  # Steam's avatar for an account that never set one: a gray question mark.
  STEAM_DEFAULT_AVATAR = "fef49e7fa7e1997310d705b2a6158ff8dc1cdfeb"

  module_function

  # A game's front page: its picked players, or else its top scorers, no two on the same score.
  def for_game(slug)
    picked = Game::FEATURED_PLAYERS.fetch(slug, []).filter_map { |steam_id| latest_featurable(slug, steam_id) }
    picked.presence || top(slug, SIZE)
  end

  # pdxscore.com: the picked players of Game::LANDING_FEATURED, in that order.
  def for_landing
    Game::LANDING_FEATURED.filter_map { |slug, steam_id| latest_featurable(slug, steam_id) }
  end

  def top(slug, count)
    results = []
    seen_scores = []
    User.where(game: slug).where.not(steam_id: Game::NEVER_FEATURED).where("score > 0")
        .order(score: :desc).limit(count * 10).pluck(:steam_id, :score).each do |steam_id, score|
      next if seen_scores.include?(score)

      result = latest_featurable(slug, steam_id) or next
      results << result
      seen_scores << score
      break if results.size == count
    end
    results.sort_by { |result| -result.score }
  end

  def latest_featurable(slug, steam_id)
    return if Game::NEVER_FEATURED.include?(steam_id)

    latest = Result.current_scoring.where(game: slug, steam_id: steam_id).order(created_at: :desc).first
    latest if latest&.recommended_snapshot.present? && own_avatar?(latest)
  end

  def own_avatar?(result)
    result.avatar_url.present? && !result.avatar_url.include?(STEAM_DEFAULT_AVATAR)
  end
end
