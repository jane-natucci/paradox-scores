# frozen_string_literal: true

# There's only one credentials.yml.enc (no per-environment split), so the
# same DSN is reachable from every environment -- guard to production only,
# otherwise every local `bin/rails test` run (and CI's test job) ships real
# events into the actual Sentry project. Confirmed this the hard way: an
# unguarded version of this file put a test-suite-only Steam::JSONError
# into production's issue feed within minutes of deploying it.
if Rails.env.production?
  Sentry.init do |config|
    config.dsn = Rails.application.credentials.sentry_dsn
    config.breadcrumbs_logger = [ :active_support_logger, :http_logger ]

    config.traces_sample_rate = 1.0

    # Add data like request headers and IP for users,
    # see https://docs.sentry.io/platforms/ruby/data-management/data-collected/ for more info
    config.send_default_pii = true
  end
end
