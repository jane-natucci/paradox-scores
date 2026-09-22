Rails.application.routes.draw do
  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  root "home#index"
  post "login", to: "sessions#create"
  delete "logout", to: "sessions#destroy"
  get "results", to: "results#index", as: :results
  get "results/:id", to: "results#show", as: :result
  post "results/:id/harder", to: "results#harder", as: :harder_result
  post "results/:id/recalculate", to: "results#recalculate", as: :recalculate_result
  get "report-bug", to: "bug_reports#new", as: :new_bug_report
  post "report-bug", to: "bug_reports#create", as: :bug_reports

  get "profile/:id", to: "profile#show", as: :profile
  get "leaderboard", to: "leaderboard#index", as: :leaderboard
  get "achievements/:id", to: "achievements#show", as: :achievement
end
