# The shared secret jane.berlin sends with its daily visitors report to fetch the
# calculation counts (see Internal::DailyCalculationsController). The same value is in
# both apps' encrypted credentials under report.token; REPORT_TOKEN overrides it.
module ReportToken
  def self.value
    ENV["REPORT_TOKEN"].presence || Rails.application.credentials.dig(:report, :token).presence
  end
end
