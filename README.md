# Paradox Scores

One Rails app serving multiple Paradox grand-strategy games, one per
subdomain (`vic3.jane.berlin` first; `hoi4`/`ck3`/`ck2` to follow -- see
`app/models/game.rb`).

Paste a Steam profile URL and get a strength score built from how *hard*
each of that player's unlocked achievements actually is, per that game's
own wiki editor-assessed difficulty ratings (`db/data/achievement_difficulty/
<slug>.yml`) -- not just how rare it is globally. Shows the score, three
AI-picked achievements to chase next, and the player's unlock history.

Achievement rarity/points/difficulty are refreshed periodically via
`bin/rails games:sync_achievements[<slug>]` / `games:assign_difficulty[<slug>]`
(omit the arg to run every game), not computed per-request.
