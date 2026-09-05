require_relative "boot"

require "rails"
# Pick the frameworks you want — no ActionCable, this app has no
# real-time features and doesn't need its pubsub config.
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
require "action_mailbox/engine"
require "action_text/engine"
require "action_view/railtie"
require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module ParadoxScores
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # `assets:precompile` boots the app with SECRET_KEY_BASE_DUMMY=1 and no
    # real env, so guard this the same way production.rb guards its own
    # ENV.fetch(...) calls. Production requires a real key; dev/test fall
    # back to a placeholder so rails commands work without one configured.
    unless ENV["SECRET_KEY_BASE_DUMMY"]
      Steam.apikey = Rails.env.production? ? ENV.fetch("STEAM_API_KEY") : ENV.fetch("STEAM_API_KEY", "dev-key-placeholder")
    end
  end
end
