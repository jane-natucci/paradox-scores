# What the players you follow have been up to: their unlocks, their calculations and
# the achievements they've started going for (shown under "Everything" only), newest
# first. All of it is public already (profiles and results are), so this only gathers
# it in one place.
class FollowingFeed
  LIMIT = 30
  KINDS = %w[all unlocks calculations].freeze

  Event = Struct.new(:kind, :at, :user, :achievement, :result) # kind: :unlock, :calculation or :focus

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
    all += focus_events(followed) if @kind == "all"
    all.sort_by { |event| -event.at.to_f }.first(@limit)
  end

  private

  def unlock_events(followed)
    users = followed.index_by(&:id)
    UserAchievement.where(user_id: users.keys).where.not(unlocked_at: nil)
                   .includes(:achievement).order(unlocked_at: :desc).limit(@limit)
                   .map { |ua| Event.new(:unlock, ua.unlocked_at, users.fetch(ua.user_id), ua.achievement, nil) }
  end

  def focus_events(followed)
    users = followed.index_by(&:id)
    TrackedAchievement.where(user_id: users.keys).includes(:achievement).order(created_at: :desc).limit(@limit)
                      .map { |tracked| Event.new(:focus, tracked.created_at, users.fetch(tracked.user_id), tracked.achievement, nil) }
  end

  def calculation_events(followed)
    users = followed.index_by(&:steam_id)
    Result.current_scoring.where(game: @user.game, steam_id: users.keys).order(created_at: :desc).limit(@limit)
          .map { |result| Event.new(:calculation, result.created_at, users.fetch(result.steam_id), nil, result) }
  end
end
