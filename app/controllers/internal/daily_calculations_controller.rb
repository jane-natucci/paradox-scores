# How many calculations (new Results) each game's site made per day, for jane.berlin's
# 7 am visitors report. Only counts, only for whoever knows the shared token (see
# ReportToken); anyone else gets a plain 404, as if the page didn't exist. Days are UTC,
# the same days the report uses.
module Internal
  class DailyCalculationsController < ActionController::API
    MAX_DAYS = 31

    def show
      expected = ReportToken.value
      provided = request.headers["X-Report-Token"].to_s
      return head :not_found if expected.blank? || !ActiveSupport::SecurityUtils.secure_compare(provided, expected)

      until_day = parse_day(params[:until]) || Date.current
      days = (params[:days].presence || 7).to_i.clamp(1, MAX_DAYS)
      first = until_day - (days - 1)

      counts = Result.where(created_at: first.beginning_of_day..until_day.end_of_day)
                     .group(:game, Arel.sql("results.created_at::date")).count
      by_day = (first..until_day).to_a

      response.headers["Cache-Control"] = "no-store"
      render json: {
        days: by_day.map(&:iso8601),
        games: Game::LIVE_SLUGS.index_with { |slug| by_day.map { |day| counts.fetch([ slug, day ], 0) } }
      }
    end

    private

    def parse_day(value)
      Date.iso8601(value.to_s) if value.present?
    rescue ArgumentError
      nil
    end
  end
end
