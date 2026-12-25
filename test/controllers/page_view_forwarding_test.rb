require "test_helper"

class PageViewForwardingTest < ActionDispatch::IntegrationTest
  BROWSER = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36".freeze

  setup do
    @old = ENV["SCORE_BELL_TOKEN"]
    ENV["SCORE_BELL_TOKEN"] = "t0ken"
    ForwardPageViewWorker.jobs.clear
  end

  teardown { @old.nil? ? ENV.delete("SCORE_BELL_TOKEN") : ENV["SCORE_BELL_TOKEN"] = @old }

  def views = ForwardPageViewWorker.jobs.map { _1["args"].first }

  test "a page queues its view with the visitor's details as CloudFront passed them on" do
    host! "eu4.example.com"
    get root_path, headers: { "User-Agent" => BROWSER, "Referer" => "https://www.reddit.com/", "Sec-Fetch-Site" => "cross-site",
                              "CloudFront-Viewer-Address" => "203.0.113.7:51234", "CloudFront-Viewer-Country" => "DE" }

    assert_response :success
    assert_equal [ { "subdomain" => "eu4", "path" => "/", "referrer" => "https://www.reddit.com/", "ip" => "203.0.113.7",
                     "user_agent" => BROWSER, "country" => "DE", "fetch_metadata" => true, "own" => false } ], views
  end

  test "the main page counts as pdxscore" do
    host! "pdxscore.com"
    get root_path

    assert_equal [ "pdxscore" ], views.map { _1["subdomain"] }
  end

  test "my own views say so" do
    sign_in_through_steam(steam_id: SteamSignIn::OWNER_ID)
    ForwardPageViewWorker.jobs.clear
    get root_path

    assert_equal [ true ], views.map { _1["own"] }
  end

  test "not for a prefetch, a Turbo frame, a redirect, a missing page or JSON, and not without a token" do
    get root_path, headers: { "X-Sec-Purpose" => "prefetch" }
    get root_path, headers: { "Sec-Purpose" => "prefetch;prerender" }
    get root_path, headers: { "Turbo-Frame" => "results" }
    get "/results/999999999"
    get "/robots.txt"
    ENV.delete("SCORE_BELL_TOKEN")
    get root_path

    assert_empty views
  end

  test "a failure to queue never breaks the page" do
    stub_module_method(ForwardPageViewWorker, :perform_async, ->(*) { raise "redis down" }) do
      get root_path
    end

    assert_response :success
  end
end
