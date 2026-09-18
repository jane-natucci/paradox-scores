namespace :users do
  desc "Re-syncs Steam achievements + a fresh Result for recently-active users (see ResyncActiveUsers) -- run daily"
  task resync_active: :environment do
    puts ResyncActiveUsers.call.inspect
  end
end
