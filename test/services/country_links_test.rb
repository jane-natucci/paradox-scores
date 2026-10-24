require "test_helper"

class CountryLinksTest < ActiveSupport::TestCase
  DATA = {
    "default_date" => "1444.11.11",
    "names" => { "France" => [ "FRA", "1444.11.11" ], "USA" => [ "USA", "1776.7.4" ], "Great Britain" => [ "GBR", "1718.12.17" ],
                 "Delhi" => [ "DLH", "1444.11.11" ], "Kong" => [ "KNG", "1444.11.11" ] }
  }.freeze

  setup { CountryLinks.reset! }
  teardown do
    Rails.configuration.x.country_links_source = ->(_base) { nil }
    CountryLinks.reset!
  end

  def with_source(source)
    Rails.configuration.x.country_links_source = source
    yield
  end

  test "links a country name to its page in the tech library, at the default start" do
    with_source(->(_) { DATA }) do
      html = CountryLinks.linkify("Starting as France, win.", game: "eu4")

      assert_includes html, %(<a target="_blank" rel="noopener" title="Open France in the tech library")
      assert_includes html, 'href="https://eu4tech.jane.berlin/#FRA/overview"'
      assert_includes html, ">France</a>, win."
      assert html.html_safe?
    end
  end

  test "opens the start the country first exists at: the USA only exists from 1776" do
    with_source(->(_) { DATA }) do
      html = CountryLinks.linkify("Start as USA in 1776 bookmark.", game: "eu4")

      assert_includes html, 'href="https://eu4tech.jane.berlin/#USA/overview/1776.7.4"'
      assert_includes CountryLinks.linkify("Form Great Britain.", game: "eu4"), 'href="https://eu4tech.jane.berlin/#GBR/overview/1718.12.17"'
    end
  end

  test "prefers the longer name and respects word boundaries" do
    with_source(->(_) { DATA }) do
      assert_not_includes CountryLinks.linkify("Francesca", game: "eu4"), "<a "
      assert_not_includes CountryLinks.linkify("Prefrance", game: "eu4"), "<a "
      assert_includes CountryLinks.linkify("Great Britain", game: "eu4"), ">Great Britain</a>"
    end
  end

  test "escapes the text it is given" do
    with_source(->(_) { DATA }) do
      html = CountryLinks.linkify(%(<script>alert("x")</script> France & more), game: "eu4")

      assert_not_includes html, "<script>"
      assert_includes html, "&lt;script&gt;"
      assert_includes html, "&amp; more"
      assert_includes html, ">France</a>"
    end
  end

  test "leaves out names the achievement uses for places, and phrases that only contain a country's name" do
    with_source(->(_) { DATA }) do
      html = CountryLinks.linkify("Own Hong Kong and the Delhi province as France.", game: "eu4", exclude: [ "Delhi" ])

      assert_not_includes html, ">Kong</a>"
      assert_not_includes html, ">Delhi</a>"
      assert_includes html, ">France</a>"
    end
  end

  test "exclusions come from the achievement's steam_api_name" do
    achievement = Achievement.new(steam_api_name: "achievement_new_new_deli")

    assert_equal [ "Delhi" ], CountryLinks.exclusions_for(achievement)
    assert_equal [], CountryLinks.exclusions_for(Achievement.new(steam_api_name: "nope"))
    assert_equal [], CountryLinks.exclusions_for(nil)
  end

  test "shows plain escaped text when the library can't be reached, and doesn't ask again straight away" do
    calls = 0
    with_source(->(_) { calls += 1; raise Timeout::Error }) do
      assert_equal "As France &amp; co.", CountryLinks.linkify("As France & co.", game: "eu4")
      CountryLinks.linkify("As France", game: "eu4")
      assert_equal 1, calls
    end
  end

  test "a game with no tech library gets plain text" do
    with_source(->(_) { DATA }) do
      assert_equal "As France.", CountryLinks.linkify("As France.", game: "ck2")
    end
  end

  test "empty or missing text is fine" do
    with_source(->(_) { DATA }) do
      assert_equal "", CountryLinks.linkify(nil, game: "eu4")
      assert_equal "", CountryLinks.linkify("", game: "eu4")
    end
  end

  test "without a configured source it downloads the library's links.json (as in production, where the config key is unset)" do
    Rails.configuration.x.country_links_source = ActiveSupport::OrderedOptions.new
    asked = []
    stub_module_method(CountryLinks, :download, ->(base) { asked << base; DATA }) do
      assert_includes CountryLinks.linkify("As France.", game: "eu4"), ">France</a>"
    end
    assert_equal [ "https://eu4tech.jane.berlin/" ], asked
  end

  test "a library that says how its links are written (Vic3: #TAG, one start) gets that shape" do
    vic3 = { "route" => "#%s", "names" => { "France" => [ "FRA" ], "Prussia" => [ "PRU" ] } }
    with_source(->(_) { vic3 }) do
      html = CountryLinks.linkify("As France, beat Prussia.", game: "vic3")

      assert_includes html, 'href="https://vic3tech.jane.berlin/#FRA"'
      assert_includes html, 'href="https://vic3tech.jane.berlin/#PRU"'
    end
  end

  test "a protected phrase keeps the country name inside it plain, and the name still links elsewhere" do
    vic3 = { "route" => "#%s", "names" => { "Prussia" => [ "PRU" ] } }
    with_source(->(_) { vic3 }) do
      html = CountryLinks.linkify("Complete the Prussia of the Balkans entry and top Prussia.", game: "vic3", protect: [ "Prussia of the Balkans" ])

      assert_equal 1, html.scan("<a ").size
      assert_includes html, "Prussia of the Balkans entry and top <a "
    end
  end

  test "the Vic3 exclusions and phrases are keyed by steam_api_name" do
    assert_equal [ "Oregon" ], CountryLinks.exclusions_for(Achievement.new(steam_api_name: "go_west_young_man"))
    assert_equal [ "Ryukyu Islands" ], CountryLinks.protected_phrases_for(Achievement.new(steam_api_name: "achievement_three_mountains"))
  end

  test "EU5 links by #TAG too, and its place names are left out by the achievement's steam_api_name" do
    eu5 = { "route" => "#%s", "names" => { "Mamluks" => [ "MAM" ], "Egypt" => [ "MAM" ], "Ayyubids" => [ "AYY" ] } }
    achievement = Achievement.new(steam_api_name: "saladin_legacy")

    with_source(->(_) { eu5 }) do
      html = CountryLinks.linkify("Starting as Ayyubids, own Egypt.", game: "eu5", exclude: CountryLinks.exclusions_for(achievement))

      assert_includes html, 'href="https://eu5tech.jane.berlin/#AYY"'
      assert_includes html, "own Egypt."
    end
    assert_equal [], CountryLinks.exclusions_for(Achievement.new(steam_api_name: "doge_coins"))
  end
end
