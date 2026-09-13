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

    # 100% sampling burns through this org's monthly reserved span quota
    # with pay-as-you-go disabled (Sentry just silently drops spans past
    # 100%, no overage risk, but losing tracing data near the end of every
    # month isn't great either) -- lowered to match eu4's own setting.
    config.traces_sample_rate = 0.1

    # Add data like request headers and IP for users,
    # see https://docs.sentry.io/platforms/ruby/data-management/data-collected/ for more info
    config.send_default_pii = true
  end
end
