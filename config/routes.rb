require "sidekiq/web"

# In production the k3s deploy (deploy-app in the ansible repo) sets
# SIDEKIQ_USERNAME/SIDEKIQ_PASSWORD from SSM Parameter Store; local dev falls back to Rails
# credentials (config/credentials.yml.enc, key: sidekiq.username/password).
Sidekiq::Web.use(Rack::Auth::Basic) do |username, password|
  expected_username = ENV.fetch("SIDEKIQ_USERNAME") { Rails.application.credentials.dig(:sidekiq, :username) }
  expected_password = ENV.fetch("SIDEKIQ_PASSWORD") { Rails.application.credentials.dig(:sidekiq, :password) }

  ActiveSupport::SecurityUtils.secure_compare(username, expected_username) &&
    ActiveSupport::SecurityUtils.secure_compare(password, expected_password)
end

Rails.application.routes.draw do
  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  mount Sidekiq::Web => "/sidekiq"

  # pdxscore.com itself: the main page, with buttons to the games.
  constraints(->(request) { Game.landing_host?(request.host) }) do
    get "/", to: "landing#show", as: :landing
    get "robots.txt", to: "landing#robots", format: false
    get "sitemap.xml", to: "landing#sitemap", format: false
  end

  root "home#index"
  get "robots.txt", to: "seo#robots", format: false
  get "sitemap.xml", to: "seo#sitemap", format: false
  post "login", to: "sessions#create"
  delete "logout", to: "sessions#destroy"
  get "results", to: "results#index", as: :results
  get "results/:id", to: "results#show", as: :result
  get "results/:id/:year", to: "year_reviews#show", as: :result_year, constraints: { year: /\d{4}/ }
  post "results/:id/harder", to: "results#harder", as: :harder_result
  post "results/:id/recalculate", to: "results#recalculate", as: :recalculate_result
  get "report-bug", to: "bug_reports#new", as: :new_bug_report
  post "report-bug", to: "bug_reports#create", as: :bug_reports

  get "profile/:id", to: "profile#show", as: :profile
  post "profile/:profile_id/follow", to: "follows#create", as: :follow_profile
  delete "profile/:profile_id/follow", to: "follows#destroy"
  patch "profile/:profile_id/wall", to: "walls#update", as: :profile_wall
  get "leaderboard", to: "leaderboard#index", as: :leaderboard
  get "achievements", to: "achievements#index", as: :achievements # JSON, for the "press f" search
  get "achievements/:id", to: "achievements#show", as: :achievement
  # Your own page, after signing in through Steam: past calculations, your pace
  # against other players, and the achievements you're currently going for.
  get "cockpit", to: "cockpit#show", as: :cockpit
  post "achievements/:achievement_id/track", to: "tracked_achievements#create", as: :track_achievement
  delete "achievements/:achievement_id/track", to: "tracked_achievements#destroy"
  # Signing in through Steam itself (proves who you are); needed to like or comment.
  get "steam/login", to: "steam_logins#new", as: :steam_login
  get "steam/callback", to: "steam_logins#callback", as: :steam_callback
  delete "steam/logout", to: "steam_logins#destroy", as: :steam_logout
  resources :news, only: [ :index, :show ] do
    resource :like, only: [ :create ], controller: "news_likes" # toggles
    resources :comments, only: [ :create, :destroy ], controller: "news_comments"
  end
end
