# Front-loaded on purpose: a meaningfully-engaged player should reach the
# middle tiers well before unlocking every achievement, so early progress
# feels rewarding while the top tiers stay reserved for near-completionists.
# Shared across every game in this app (not per-game data) -- messages are
# kept generic rather than flavored to any one title. Not an ActiveRecord
# model -- just a lookup table shared by ApplicationHelper (for display)
# and Result (to snapshot at creation time).
class ScoreTier
  ALL = [
    { min: 8500, key: "gold", name: "Legend",
      message: "Legendary. Your name belongs in the history books — this is elite company." },
    { min: 6500, key: "violet", name: "Master",
      message: "A true master of this game. Your achievement collection speaks for itself." },
    { min: 4500, key: "red", name: "Expert",
      message: "Impressive mastery — you've clearly put in the work across many playthroughs. Not many players get this far." },
    { min: 3000, key: "blue", name: "Veteran",
      message: "A veteran with real accomplishments to show for it. The rarer achievements are within reach now." },
    { min: 1500, key: "green", name: "Skilled",
      message: "Solid progress — you're clearly getting the hang of this. Keep chasing those next achievements." },
    { min: 500, key: "yellow", name: "Adept",
      message: "You're finding your footing. A few more playthroughs and you'll be climbing the ranks in no time." },
    { min: 0, key: "brown", name: "Novice",
      message: "Every playthrough starts somewhere. Keep playing and unlocking — your score will climb fast from here." }
  ].freeze

  def self.for(score)
    ALL.find { |tier| score >= tier[:min] }
  end
end
