require "test_helper"

class BugReportsControllerTest < ActionDispatch::IntegrationTest
  def log_in_as(steam_id, display_name:)
    stub_module_method(Steam::User, :summary, { "personaname" => display_name }) do
      stub_module_method(Steam::UserStats, :player_achievements, { "achievements" => [] }) do
        post login_path, params: { profile_url: steam_id }
      end
    end
  end

  test "GET new redirects logged-out visitors to log in first" do
    get new_bug_report_path

    assert_redirected_to root_path
    assert_equal "Log in first to report a bug.", flash[:alert]
  end

  test "GET new shows the form to a logged-in user" do
    log_in_as("76500000000000060", display_name: "Reporter")

    get new_bug_report_path

    assert_response :success
    assert_match "Report a bug", response.body
  end

  test "POST create saves the bug report for the current user and redirects with a thank-you" do
    log_in_as("76500000000000061", display_name: "Reporter2")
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
    log_in_as("76500000000000062", display_name: "Reporter3")

    assert_no_difference "BugReport.count" do
      post bug_reports_path, params: { bug_report_message: "" }
    end

    assert_response :unprocessable_entity
  end

  test "POST create is rejected for a visitor who isn't logged in" do
    assert_no_difference "BugReport.count" do
      post bug_reports_path, params: { bug_report_message: "Something is broken" }
    end

    assert_redirected_to root_path
  end
end
