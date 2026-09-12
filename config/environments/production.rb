require "active_support/core_ext/integer/time"

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # Code is not reloaded between requests.
  config.enable_reloading = false

  # Eager load code on boot for better performance and memory savings (ignored by Rake tasks).
  config.eager_load = true

  # Full error reports are disabled.
  config.consider_all_requests_local = false

  # Turn on fragment caching in view templates.
  config.action_controller.perform_caching = true

  # Cache assets for far-future expiry since they are all digest stamped.
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = "http://assets.example.com"

  # Store uploaded files on the local file system (see config/storage.yml for options).
  config.active_storage.service = :local

  # CloudFront terminates HTTPS and forwards to this app over plain HTTP, so
  # without this Rails thinks every request is HTTP — causing the browser's
  # (correct) https:// Origin header to mismatch request.base_url and fail
  # CSRF's origin check with an InvalidAuthenticityToken/422 on every POST.
  config.assume_ssl = true

  # Force all access to the app over SSL, use Strict-Transport-Security, and use secure cookies.
  config.force_ssl = true

  # Skip http-to-https redirect for the default health check endpoint.
  # config.ssl_options = { redirect: { exclude: ->(request) { request.path == "/up" } } }

  # Log to STDOUT with the current request id as a default log tag.
  config.log_tags = [ :request_id ]
  config.logger   = ActiveSupport::TaggedLogging.logger(STDOUT)

  # Change to "debug" to log everything (including potentially personally-identifiable information!).
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  # Prevent health checks from clogging up the logs.
  config.silence_healthcheck_path = "/up"

  # Don't log any deprecations.
  config.active_support.report_deprecations = false

  # No background jobs or cross-request caching in this app — defaults (in-process
  # memory store, :async job adapter) are fine for a single-server, single-process app.

  # Bug-report notifications (see BugReport#after_create_commit) go out via
  # deliver_later on the in-process :async adapter, so a delivery failure here
  # never affects the request that created the report -- it just means the
  # notification silently doesn't arrive.
  config.action_mailer.raise_delivery_errors = false

  # Set host to be used by links generated in mailer templates. Not
  # actually used for anything mailer-side today -- the bug report mailer
  # includes the game name/page_url as plain text rather than a route
  # helper, since this app has no single home domain (one per game
  # subdomain) -- but Action Mailer requires this be set to something.
  config.action_mailer.default_url_options = { host: "jane.berlin" }

  # Local-only relay on the host (see ansible/cool-fish.yml's postfix setup)
  # that delivers to ec2-user's own mailbox -- reachable at the docker0
  # bridge gateway, not localhost, since that's the container's own loopback.
  config.action_mailer.smtp_settings = {
    address: ENV.fetch("BUG_REPORT_SMTP_ADDRESS", "172.17.0.1"),
    port: 25,
    enable_starttls_auto: false
  }

  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Only use :id for inspections in production.
  config.active_record.attributes_for_inspect = [ :id ]

  # Enable DNS rebinding protection and other `Host` header attacks.
  # config.hosts = [
  #   "example.com",     # Allow requests from example.com
  #   /.*\.example\.com/ # Allow requests from subdomains like `www.example.com`
  # ]
  #
  # Skip DNS rebinding protection for the default health check endpoint.
  # config.host_authorization = { exclude: ->(request) { request.path == "/up" } }
end
