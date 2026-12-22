# Example results shown in a small carousel (home/_sample_results): what a player gets for pasting their profile.
# Each is someone's latest result, and only one with recommendations: one without them (an old bug) would make a
# poor example, and so would a player with no picture of their own (Steam's default question mark). Top scorers come from a game's top 10 with no two on the same score, a different few each day
# (the same all day, for everyone).
module SampleResults
  SIZE = 3
  # Steam's avatar for an account that never set one: a gray question mark.
  STEAM_DEFAULT_AVATAR = "fef49e7fa7e1997310d705b2a6158ff8dc1cdfeb"
  POOL = 10

  module_function

  # A game's front page: the sample player (Game::SAMPLE_STEAM_ID) first, then two of today's top scorers.
  # In a game outside Game::SAMPLE_SLUGS, or if the sample player has no such result there, three top scorers.
  def for_game(slug)
    sample = latest_featurable(slug, Game::SAMPLE_STEAM_ID) if Game::SAMPLE_SLUGS.include?(slug)
    [ sample, *todays_top(slug, sample ? SIZE - 1 : SIZE) ].compact
  end

  # pdxscore.com: the sample player's Victoria 3 result, then one of today's top scorers in each other featured game.
  def for_landing
    first, *others = Game::CAROUSEL_SLUGS
    [ latest_featurable(first, Game::SAMPLE_STEAM_ID), *others.map { |slug| todays_top(slug, 1).first } ].compact
  end

  def todays_top(slug, count)
    pool = []
    seen_scores = []
    User.where(game: slug).where.not(steam_id: Game::SAMPLE_STEAM_ID).where("score > 0")
        .order(score: :desc).limit(POOL * 3).pluck(:steam_id, :score).each do |steam_id, score|
      next if seen_scores.include?(score)

      result = latest_featurable(slug, steam_id) or next
      pool << result
      seen_scores << score
      break if pool.size == POOL
    end

    pool.shuffle(random: Random.new(Date.current.jd)).first(count).sort_by { |result| -result.score }
  end

  def latest_featurable(slug, steam_id)
    latest = Result.current_scoring.where(game: slug, steam_id: steam_id).order(created_at: :desc).first
    latest if latest&.recommended_snapshot.present? && own_avatar?(latest)
  end

  def own_avatar?(result)
    result.avatar_url.present? && !result.avatar_url.include?(STEAM_DEFAULT_AVATAR)
  end
end
