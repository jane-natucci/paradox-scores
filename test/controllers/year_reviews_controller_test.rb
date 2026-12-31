require "test_helper"

class YearReviewsControllerTest < ActionDispatch::IntegrationTest
  # Test requests send no user agent, which counts as a bot (see Crawler). The refresh is only for people: a browser's
  # user agent, and the Sec-Fetch-Site header every current browser sends with it.
  BROWSER_USER_AGENT = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/153.0.0.0 Safari/537.36"
  BROWSER = { "User-Agent" => BROWSER_USER_AGENT, "Sec-Fetch-Site" => "cross-site" }.freeze

  def result_for(name, steam_id, unlocks, game: "vic3", created_at: Time.current)
    Result.create!(game: game, steam_id: steam_id, display_name: name, score: 100, tier_key: "brown", tier_name: "Novice",
                   unlocked_count: unlocks.size, total_achievements_count: 6, created_at: created_at,
                   unlocked_snapshot: unlocks.map { |unlock| { "name" => unlock.titleize, "steam_api_name" => unlock,
                                                               "difficulty_tier" => "easy", "difficulty_points" => 5,
                                                               "unlocked_at" => "2026-07-01T10:00:00Z" } })
  end

  setup do
    @names = %w[ach_a ach_b ach_c ach_d ach_e ach_f]
    @names.each_with_index do |name, i|
      Achievement.create!(game: "vic3", steam_api_name: name, name: name.titleize, global_percent: 10 + i, points: 10,
                          rarity_tier: "brown", difficulty_points: 5, difficulty_tier: "easy", synced_at: Time.current)
    end
  end

  test "shows the player's year and their soulmates, without requiring login" do
    result = result_for("Yearling", "76500000000002001", @names.first(5))
    result_for("Twin", "76500000000002002", @names.first(5))

    get result_year_path(result, 2026)

    assert_response :success
    assert_select "h1", "Yearling's 2026 in Victoria 3"
    assert_select "#soulmates", /Twin/
    assert_select "#soulmates a[href=?]", result_year_path(Result.find_by(display_name: "Twin"), 2026)
    assert_match "July", response.body
    assert_select "#soulmates", /People who play a lot like Yearling\..*friend requests/m
    assert_select "#score-growth", /\+25 points.*from 0 to 25/m
    assert_select "#score-growth [data-bar='7']"
    assert_match %r{\[data-bar="7"\]:is\(:hover, :focus\)\) \[data-unlock\]:not\(\[data-unlock="7"\]\)}, response.body
    assert_select "a[href=?]", achievement_path(Achievement.find_by(steam_api_name: "ach_a"))
  end

  test "an older result opens the player's newest one" do
    old = result_for("Yearling", "76500000000002003", @names.first(5), created_at: 2.days.ago)
    latest = result_for("Yearling", "76500000000002003", @names)

    get result_year_path(old, 2026)

    assert_redirected_to result_year_path(latest, 2026)
  end

  test "another game's result goes to that game's site" do
    result = result_for("Elsewhere", "76500000000002004", @names.first(5), game: "hoi4")

    get result_year_path(result, 2026)

    assert_redirected_to "https://hoi4.pdxscore.com#{result_year_path(result, 2026)}"
  end

  test "404s for a year in the future" do
    result = result_for("Yearling", "76500000000002005", @names.first(5))

    get result_year_path(result, Date.current.year + 1)

    assert_response :not_found
  end

  test "the result page links to it in December" do
    result = result_for("Yearling", "76500000000002006", @names.first(5))

    travel_to Date.new(2026, 12, 24) do
      get result_path(result)
    end

    assert_select "a#year-in-review[href=?]", result_year_path(result, 2026), /Yearling's 2026 in Victoria 3/
  end

  test "wishes a merry Christmas in the season of that year only" do
    result = result_for("Yearling", "76500000000002007", @names.first(5))

    travel_to Date.new(2026, 12, 24) do
      get result_year_path(result, 2026)
      assert_select "#season-greeting", /Merry Christmas!.*profitable tooling workshops.* in 2027!/m
      assert_select "#season-greeting a[href=?]", "https://pdxscore.com/", "pdxscore.com"

      get result_year_path(result, 2025)
      assert_select "#season-greeting", false
    end
  end

  test "a year without unlocks points down to the soulmates" do
    result = result_for("Yearling", "76500000000002008", @names.first(5))
    result_for("Twin", "76500000000002009", @names.first(5))

    get result_year_path(result, 2025)

    assert_select "#quiet-year", /No new achievements in 2025/
    assert_select "#quiet-year svg.animate-bounce"
    assert_select "#score-growth", false

    get result_year_path(result, 2026)
    assert_select "#quiet-year", false
  end

  test "opening the page picks up new unlocks from Steam, at most once an hour per player" do
    steam_id = "76500000000002010"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "Fresh", score: 0, synced_at: 2.hours.ago,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    old = Result.snapshot(user)
    steam_calls = 0
    steam = lambda do |*|
      steam_calls += 1
      { "achievements" => [ { "apiname" => "ach_f", "achieved" => 1, "unlocktime" => Time.utc(2026, 12, 20).to_i } ] }
    end

    stub_module_method(Steam::UserStats, :player_achievements, steam) do
      get result_year_path(old, 2026), headers: BROWSER
      fresh = Result.where(steam_id: steam_id).order(:created_at).last
      assert_not_equal old, fresh
      assert_redirected_to result_year_path(fresh, 2026)

      follow_redirect!
      assert_select "h2", /Score in 2026/
      assert_match "Ach F", response.body
    end

    assert_equal 1, steam_calls
    assert_in_delta Time.current, user.reload.last_seen_at, 5.seconds, "a person opening the page counts as coming by"
    assert_equal 1, NotifyNewResultWorker.jobs.size
    assert_equal "visit", NotifyNewResultWorker.jobs.first["args"].last, "the push says a visit refreshed it"
  end

  test "a crawler sees the last calculation, without asking Steam or the AI" do
    user = User.create!(game: "vic3", steam_id: "76500000000002012", display_name: "Crawled", score: 0, synced_at: 2.hours.ago,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)

    stub_module_method(Steam::UserStats, :player_achievements, ->(*) { flunk "a crawler made a Steam call" }) do
      stub_module_method(RecommendNextAchievements, :call, ->(*, **) { flunk "a crawler made an AI call" }) do
        get result_year_path(result, 2026), headers: { "User-Agent" => "RiverBot/1.0 (+https://river.ai/bot)" }
      end
    end

    assert_response :success
    assert_equal [ result ], Result.where(steam_id: user.steam_id).to_a
    assert_empty NotifyNewResultWorker.jobs
    assert_nil user.reload.last_seen_at, "a crawler doesn't count as anybody coming by"
  end

  test "a bot dressed as a browser, without the Sec-Fetch-Site header, sees the last calculation" do
    user = User.create!(game: "vic3", steam_id: "76500000000002017", display_name: "Dressed", score: 0, synced_at: 2.hours.ago,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)

    stub_module_method(Steam::UserStats, :player_achievements, ->(*) { flunk "a bot made a Steam call" }) do
      stub_module_method(RecommendNextAchievements, :call, ->(*, **) { flunk "a bot made an AI call" }) do
        get result_year_path(result, 2026), headers: { "User-Agent" => BROWSER_USER_AGENT, "Referer" => "https://www.google.com/" }
      end
    end

    assert_response :success
    assert_equal [ result ], Result.where(steam_id: user.steam_id).to_a
    assert_empty NotifyNewResultWorker.jobs
    assert_nil user.reload.last_seen_at, "a bot doesn't count as anybody coming by"
  end

  test "a private profile just shows the last calculation" do
    user = User.create!(game: "vic3", steam_id: "76500000000002011", display_name: "Private", score: 0,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = Result.snapshot(user)

    stub_module_method(Steam::UserStats, :player_achievements, ->(*) { raise Steam::SteamError }) do
      get result_year_path(result, 2026), headers: BROWSER
    end

    assert_response :success
    assert_select "h1", "Private's 2026 in Victoria 3"
  end

  test "soulmates can be followed on their profiles, after signing in through Steam" do
    result = result_for("Yearling", "76500000000002012", @names.first(5))
    twin = User.create!(game: "vic3", steam_id: "76500000000002013", display_name: "Twin", score: 25, synced_at: Time.current,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result_for("Twin", twin.steam_id, @names.first(5))

    get result_year_path(result, 2026)

    assert_select "#soulmates a[href=?]", "#{profile_path(twin)}#player", "Follow"
    assert_select "#soulmates a[href=?]", steam_login_path(return_to: result_year_path(result, 2026)), "signing in with Steam"
  end

  test "a soulmate you already follow shows Following instead of Follow" do
    me = User.create!(game: "vic3", steam_id: "76500000000002014", display_name: "Me", score: 25, synced_at: Time.current,
                       recommended_achievement_ids: [], recommendations_source_hash: "x")
    result = result_for("Me", me.steam_id, @names.first(5))
    Achievement.where(steam_api_name: @names.first(5)).find_each { |achievement| me.user_achievements.create!(achievement: achievement) }
    twin = User.create!(game: "vic3", steam_id: "76500000000002015", display_name: "Twin", score: 25, synced_at: Time.current,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    result_for("Twin", twin.steam_id, @names.first(5))
    me.follows.create!(followed: twin)
    sign_in_through_steam(steam_id: me.steam_id, name: "Me")

    get result_year_path(result, 2026)

    assert_select "#soulmates a[href=?]", "#{profile_path(twin)}#player", "Following ✓"
    assert_select "#soulmates a", text: "Follow", count: 0
  end

  test "unlocks the background refresh already synced show up without asking Steam again" do
    steam_id = "76500000000002016"
    user = User.create!(game: "vic3", steam_id: steam_id, display_name: "Busy", score: 0, synced_at: 2.hours.ago,
                         recommended_achievement_ids: [], recommendations_source_hash: "x")
    old = Result.snapshot(user)
    UserAchievement.create!(user: user, achievement: Achievement.find_by(steam_api_name: "ach_b"), unlocked_at: Time.utc(2026, 12, 8))
    user.update!(synced_at: 5.minutes.ago)

    stub_module_method(Steam::UserStats, :player_achievements, ->(*) { flunk "Steam was asked again" }) do
      get result_year_path(old, 2026), headers: BROWSER
    end

    fresh = Result.where(steam_id: steam_id).order(:created_at).last
    assert_not_equal old, fresh
    assert_equal 1, fresh.unlocked_count
    assert_redirected_to result_year_path(fresh, 2026)
  end
end
