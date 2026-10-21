# Reads how long a user has played their game from Steam's owned-games list and stores
# it on the user (User#playtime_minutes). Runs at the end of SyncUserSteamAchievements,
# so on login, recalculation and the daily resync, and never gets in their way: any
# failure (Steam slow, profile private, game not in the list) leaves the number as it
# was and is only logged. The list is fetched whole and searched, because Steam's
# appids filter can't be passed as a plain query parameter.
class SyncUserPlaytime
  # Off in the test suite (see test_helper): sync tests must not reach Steam.
  class << self
    attr_accessor :enabled
  end
  self.enabled = true

  def self.call(user)
    return unless enabled

    minutes = new(user).minutes
    user.update!(playtime_minutes: minutes) if minutes
  rescue StandardError => error
    Rails.logger.warn("Playtime not synced for user #{user.id}: #{error.class}: #{error.message}")
  end

  def initialize(user)
    @user = user
  end

  # Nil when Steam doesn't tell: no list (private "Game details"), or the game isn't in it.
  def minutes
    games = Array(Steam::Player.owned_games(@user.steam_id, params: { include_played_free_games: 1 })["games"])
    entry = games.find { |game| game["appid"].to_i == @user.game_config[:steam_app_id] }
    entry && entry["playtime_forever"].to_i
  end
end
