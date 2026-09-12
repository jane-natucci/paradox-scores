class BugReportsController < ApplicationController
  def new
    return redirect_to(root_path, alert: "Log in first to report a bug.") unless current_user

    @bug_report = BugReport.new
  end

  def create
    return redirect_to(root_path, alert: "Log in first to report a bug.") unless current_user

    @bug_report = current_user.bug_reports.new(message: params[:bug_report_message], page_url: params[:page_url])

    if @bug_report.save
      redirect_to root_path, notice: "Thanks -- your bug report was submitted."
    else
      flash.now[:alert] = @bug_report.errors.full_messages.to_sentence
      render :new, status: :unprocessable_entity
    end
  end
end
