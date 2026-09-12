require "test_helper"

class BugReportTest < ActiveSupport::TestCase
  test "requires a message" do
    user = User.create!(game: "vic3", steam_id: "76500000000000070", display_name: "Tester")
    report = BugReport.new(user: user, message: "")

    assert_not report.valid?
    assert_includes report.errors[:message], "can't be blank"
  end

  test "is destroyed when its user is destroyed" do
    user = User.create!(game: "vic3", steam_id: "76500000000000071", display_name: "Tester2")
    BugReport.create!(user: user, message: "Something broke")

    user.destroy!

    assert_equal 0, BugReport.count
  end
end
