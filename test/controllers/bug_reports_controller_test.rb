require "test_helper"

class BugReportsControllerTest < ActionDispatch::IntegrationTest
  # Reporting needs Steam's own sign-in and a calculated score in this game.
  def sign_in_as_player(steam_id, display_name:)
    User.create!(game: "vic3", steam_id: steam_id, display_name: display_name, score: 0,
                 recommended_achievement_ids: [], recommendations_source_hash: "x")
    sign_in_through_steam(steam_id: steam_id, name: display_name)
  end

  test "GET new sends logged-out visitors to Steam's sign-in" do
    get new_bug_report_path

    assert_redirected_to steam_login_path(return_to: new_bug_report_path)
    assert_equal "Sign in through Steam to report a bug.", flash[:alert]
  end

  test "GET new shows the form to a logged-in user" do
    sign_in_as_player("76500000000000060", display_name: "Reporter")

    get new_bug_report_path

    assert_response :success
    assert_match "Report a bug", response.body
  end

  test "POST create saves the bug report for the current user and redirects with a thank-you" do
    sign_in_as_player("76500000000000061", display_name: "Reporter2")
    user = User.find_by(steam_id: "76500000000000061")

    post bug_reports_path, params: { bug_report_message: "Something is broken", page_url: "https://vic3.jane.berlin/results/1" }

    assert_redirected_to root_path
    assert_equal "Thanks -- your bug report was submitted.", flash[:notice]
    report = BugReport.last
    assert_equal user.id, report.user_id
    assert_equal "Something is broken", report.message
    assert_equal "https://vic3.jane.berlin/results/1", report.page_url
  end

  test "POST create re-renders the form with an error when the message is blank" do
    sign_in_as_player("76500000000000062", display_name: "Reporter3")

    assert_no_difference "BugReport.count" do
      post bug_reports_path, params: { bug_report_message: "" }
    end

    assert_response :unprocessable_entity
  end

  test "POST create is rejected for a visitor who isn't logged in" do
    assert_no_difference "BugReport.count" do
      post bug_reports_path, params: { bug_report_message: "Something is broken" }
    end

    assert_redirected_to steam_login_path(return_to: new_bug_report_path)
  end

  test "a pasted profile URL alone isn't enough" do
    stub_module_method(Steam::User, :summary, { "personaname" => "Claim" }) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: "76500000000000063" }
      end
    end

    assert_no_difference "BugReport.count" do
      post bug_reports_path, params: { bug_report_message: "Something is broken" }
    end

    assert_redirected_to steam_login_path(return_to: new_bug_report_path)
  end

  test "signed in through Steam but no score calculated here yet: told to calculate first" do
    sign_in_through_steam(steam_id: "76500000000000064")

    assert_no_difference "BugReport.count" do
      post bug_reports_path, params: { bug_report_message: "Something is broken" }
    end

    assert_redirected_to root_path
    assert_match "Calculate your score first", flash[:alert]
  end
end
