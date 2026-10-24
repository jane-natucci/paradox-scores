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

## Search engines (SEO)

Sitemap, `robots.txt`, canonical addresses and preview images are served by `SeoController` and the layouts. What each site needs, the checklists for a new site or a new page, and the weekly check that tests all of them live in the private `terraform-cloud` repo: `seo/README.md`.
