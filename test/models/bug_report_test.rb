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

  test "notifies ec2-user by mail on creation, naming which game it's about" do
    user = User.create!(game: "vic3", steam_id: "76500000000000072", display_name: "Tester3")

    perform_enqueued_jobs do
      BugReport.create!(user: user, message: "Something broke")
    end

    mail = ActionMailer::Base.deliveries.last
    assert_equal [ "ec2-user@localhost" ], mail.to
    assert_match "Victoria 3", mail.subject
    assert_match "Tester3", mail.subject
    assert_match "Something broke", mail.body.to_s
  end
end
