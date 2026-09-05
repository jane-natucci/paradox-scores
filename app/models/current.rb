# Per-request current game, set once in ApplicationController from the
# subdomain (see #set_current_game!). Deliberately NOT used by anything
# that runs outside a request (rake tasks) -- those take an explicit
# `game:` argument instead, so Current never leaks into standalone code.
class Current < ActiveSupport::CurrentAttributes
  attribute :game
end
