# Behind the Steam sign-in: a pasted profile URL only claims who you are, and a bug
# report is filed under a real player.
class BugReportsController < ApplicationController
  before_action { require_steam_sign_in!(new_bug_report_path, "Sign in through Steam to report a bug.") }
  before_action :require_calculated_user

  def new
    @bug_report = BugReport.new
  end

  def create
    @bug_report = verified_user.bug_reports.new(message: params[:bug_report_message], page_url: params[:page_url])

    if @bug_report.save
      redirect_to root_path, notice: "Thanks -- your bug report was submitted."
    else
      flash.now[:alert] = @bug_report.errors.full_messages.to_sentence
      render :new, status: :unprocessable_entity
    end
  end

  private

  def require_calculated_user
    return if verified_user

    redirect_to root_path, alert: "Calculate your score first, then you can report a bug.", status: :see_other
  end
end
