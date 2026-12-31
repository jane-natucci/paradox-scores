# Paradox Scores

One Rails app serving several Paradox grand strategy games, each on its own
subdomain of [pdxscore.com](https://pdxscore.com): `eu4`, `eu5`, `vic3`,
`hoi4`, `ck3`, `ck2` and `stellaris`. The list lives in `app/models/game.rb`.

Paste a Steam profile URL and get a strength score built from how *hard*
each of the player's unlocked achievements actually is, by that game's
own wiki editor difficulty ratings (`db/data/achievement_difficulty/<slug>.yml`),
not just how rare it is globally. Shows the score, three AI picked
achievements to chase next, and the player's unlock history.

Achievement rarity, points and difficulty are refreshed now and then with
`bin/rails games:sync_achievements[<slug>]` and `games:assign_difficulty[<slug>]`
(leave out the argument to run every game), not computed per request.

## Search engines (SEO)

Sitemap, `robots.txt`, canonical addresses and preview images are served by `SeoController` and the layouts. What each site needs, the checklists for a new site or a new page, and the weekly check that tests all of them live in the private `terraform-cloud` repo: `seo/README.md`.
