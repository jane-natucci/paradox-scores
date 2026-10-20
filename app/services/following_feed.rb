# What the players you follow have been up to: their unlocks and their calculations,
# newest first. Both are public already (profiles and results are), so this only
# gathers them in one place.
class FollowingFeed
  LIMIT = 30
  KINDS = %w[all unlocks calculations].freeze

  Event = Struct.new(:kind, :at, :user, :achievement, :result)

  def self.for(user, kind: "all", limit: LIMIT)
    new(user, kind, limit).events
  end

  def initialize(user, kind, limit)
    @user = user
    @kind = KINDS.include?(kind) ? kind : "all"
    @limit = limit
  end

  attr_reader :kind

  def events
    followed = @user.followed_users.to_a
    return [] if followed.empty?

    all = []
    all += unlock_events(followed) unless @kind == "calculations"
    all += calculation_events(followed) unless @kind == "unlocks"
    all.sort_by { |event| -event.at.to_f }.first(@limit)
  end

  private

  def unlock_events(followed)
    users = followed.index_by(&:id)
    UserAchievement.where(user_id: users.keys).where.not(unlocked_at: nil)
                   .includes(:achievement).order(unlocked_at: :desc).limit(@limit)
                   .map { |ua| Event.new(:unlock, ua.unlocked_at, users.fetch(ua.user_id), ua.achievement, nil) }
  end

  def calculation_events(followed)
    users = followed.index_by(&:steam_id)
    Result.current_scoring.where(game: @user.game, steam_id: users.keys).order(created_at: :desc).limit(@limit)
          .map { |result| Event.new(:calculation, result.created_at, users.fetch(result.steam_id), nil, result) }
  end
end
