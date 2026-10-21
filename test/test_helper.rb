ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"
Sidekiq.testing!(:fake)
SyncUserPlaytime.enabled = false # a second Steam call on every sync; its own tests turn it on

module ActiveSupport
  class TestCase
    include ActiveJob::TestHelper

    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    # Sidekiq::Testing.fake! (see above) queues jobs into an in-memory
    # array per worker class instead of running them -- without clearing,
    # jobs enqueued by one test would still be sitting there for the next
    # test in the same process to see.
    setup { Sidekiq::Worker.clear_all }

    # Add more helper methods to be used by all tests here...

    # Minitest 6 dropped Object#stub, and the steam-api gem exposes plain
    # module methods (Steam::UserStats.game_schema, etc.) rather than an
    # injectable client, so tests swap the method out for the duration of
    # the block and restore the original afterward.
    def stub_module_method(mod, method_name, return_value)
      original = mod.singleton_class.instance_method(method_name)
      mod.define_singleton_method(method_name) do |*args, **kwargs|
        return_value.respond_to?(:call) ? return_value.call(*args, **kwargs) : return_value
      end
      yield
    ensure
      mod.singleton_class.define_method(method_name, original)
    end

    # Swap a constant (e.g. a controller's feature flag) for the duration
    # of the block, same swap-and-restore shape as stub_module_method.
    def stub_const(mod, const_name, value)
      original = mod.const_get(const_name)
      mod.send(:remove_const, const_name)
      mod.const_set(const_name, value)
      yield
    ensure
      mod.send(:remove_const, const_name)
      mod.const_set(const_name, original)
    end

    # For tests that need to exercise a retry loop's give-up-eventually
    # path without actually waiting out its backoff delays.
    def without_sleep(klass)
      original = klass.instance_method(:sleep)
      klass.define_method(:sleep) { |*| }
      yield
    ensure
      klass.define_method(:sleep, original)
    end

    # The default game for tests that don't care which one -- most
    # service-level tests use this directly; controller/integration tests
    # that need to exercise subdomain resolution itself set `host:` per
    # request instead (see ApplicationController#set_current_game!).
    VIC3 = Game.find_by_slug!("vic3")
  end
end

# Every request needs a subdomain that resolves to a real game (see
# ApplicationController#set_current_game!) -- Rails' default test host
# ("www.example.com") doesn't, so every integration test defaults to
# vic3.example.com instead. Tests that specifically exercise subdomain
# resolution (see the dedicated controller test) override this per-request.
class ActionDispatch::IntegrationTest
  setup { host! "vic3.example.com" }
end

# Signing in through Steam, through the real callback, with Steam's own say-so
# (SteamOpenid) and the profile lookup stubbed.
module SteamSignIn
  STEAM_ID = "76561198000000042".freeze
  OWNER_ID = "76561199079570785".freeze

  def sign_in_through_steam(steam_id: STEAM_ID, name: "Commenter", avatar: "https://avatars.steamstatic.com/abc_full.jpg", return_to: nil)
    get steam_login_path(return_to: return_to) if return_to
    summary = { "personaname" => name, "avatarfull" => avatar }
    stub_module_method(SteamOpenid, :verify_steam_id, steam_id) do
      stub_module_method(Steam::User, :summary, summary) do
        get steam_callback_path, params: { "openid.return_to" => "http://vic3.example.com#{steam_callback_path}" }
      end
    end
  end
end

class ActionDispatch::IntegrationTest
  include SteamSignIn
end
