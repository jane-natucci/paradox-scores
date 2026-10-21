# One row per completed "Sign in through Steam" (see SteamLoginsController).
class SteamLogin < ApplicationRecord
  validates :steam_id, :game, presence: true

  # Records a sign-in; true when this Steam id had never signed in (anywhere) before.
  def self.record(steam_id:, game:)
    first = !exists?(steam_id: steam_id)
    create!(steam_id: steam_id, game: game)
    first
  end
end
