require "test_helper"

# The whole umbrella-app mechanism rests on request.subdomain correctly
# resolving a game slug (see ApplicationController#set_current_game!) --
# this asserts that directly rather than trusting it by manual check alone.
class SubdomainResolutionTest < ActionDispatch::IntegrationTest
  test "renders the game matching the request's subdomain" do
    host! "vic3.example.com"
    get root_path

    assert_response :success
    assert_select "h1", text: "Victoria 3 Strength Score"
  end

  test "a different subdomain renders its own game" do
    host! "hoi4.example.com"
    get root_path

    assert_response :success
    assert_select "h1", text: "Hearts of Iron IV Strength Score"
  end

  test "an unrecognized subdomain 404s rather than silently rendering a default game" do
    # ActionController::RoutingError is "rescuable" (config.action_dispatch.
    # show_exceptions in test.rb) -- Rails renders the standard error
    # response for it rather than letting it propagate to the test, so
    # this checks the response rather than asserting the raise directly.
    host! "notagame.example.com"
    get root_path

    assert_response :not_found
  end

  test "plain localhost falls back to DEV_DEFAULT_GAME outside production" do
    host! "localhost"
    ENV["DEV_DEFAULT_GAME"] = "ck2"
    get root_path

    assert_response :success
    assert_select "h1", text: "Crusader Kings II Strength Score"
  ensure
    ENV.delete("DEV_DEFAULT_GAME")
  end
end
