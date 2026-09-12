class BugReportMailer < ApplicationMailer
  def notify(bug_report)
    @bug_report = bug_report
    game_name = bug_report.user.game_config[:name]
    mail(to: "ec2-user@localhost", subject: "#{game_name} Strength Score bug report from #{bug_report.user.display_name}")
  end
end
