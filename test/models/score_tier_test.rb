require "test_helper"

class ScoreTierTest < ActiveSupport::TestCase
  test "for buckets score into the front-loaded tiers, highest-first" do
    assert_equal "brown", ScoreTier.for(0)[:key]
    assert_equal "yellow", ScoreTier.for(500)[:key]
    assert_equal "green", ScoreTier.for(1500)[:key]
    assert_equal "blue", ScoreTier.for(3000)[:key]
    assert_equal "red", ScoreTier.for(4500)[:key]
    assert_equal "violet", ScoreTier.for(6500)[:key]
    assert_equal "gold", ScoreTier.for(8500)[:key]
  end
end
