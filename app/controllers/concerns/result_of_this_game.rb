# Every game's Results share one table and id space, so a result id can belong to a DIFFERENT game than
# the subdomain it was opened on (typed or guessed, or an old link to the wrong subdomain). Pages about
# one result send those to the right game's subdomain instead of showing them as this game's own.
module ResultOfThisGame
  private

  # The result, or nil after redirecting to the same path on its own game's subdomain.
  def find_result_of_this_game(id)
    result = Result.find(id)
    return result if result.game == current_game[:slug]

    # Result#game has no DB/model-level constraint tying it to a real game slug -- resolve it through
    # Game.find_by_subdomain (the same lookup current_game itself goes through) rather than interpolating
    # it directly, so a corrupted/unexpected value 404s instead of ever building a redirect to an
    # arbitrary host.
    game = Game.find_by_subdomain(result.game) or raise ActionController::RoutingError, "Unknown game: #{result.game}"
    # allow_other_host: safe -- the host just came from that fixed, known-good lookup above, never
    # straight from result.game/params.
    redirect_to "#{Game.url(game)}#{request.path}", allow_other_host: true
    nil
  end
end
