# TarGames

A small suite of family puzzle games for the browser, served with GitHub Pages. There's no build step: each game is plain HTML and JavaScript.

| Folder | What it is |
| --- | --- |
| `index.html` | The game picker |
| `sudoku/` | Sudoku: Easy to Expert, Kids 4×4 and 6×6, a Daily, Help that explains the next move |
| `trail/` | Trail: draw one path through every square, passing the numbers in order, without crossing walls. Easy (7×7, numbers only), Hard (7×7 with walls) and a 6×6 Daily |
| `bees/` | Bee Kingdom, a dice-and-meadows board game for 1–5 players, each on their own phone (being built: see `bees/PLAN.md`). `card-gallery.html` shows the whole card set |
| `ios/` | The native iPhone app, TarGames: a home screen with Sudoku, Trail, Webs, Brick Smash, Glass Points and Bee Kingdom inside, all in Swift. Webs is a theme-word search in Bee Kingdom's old-print look, with three levels and a Game Center leaderboard for each (`webs.easy`, `webs.medium`, `webs.hard`): add themes to `design/webs/themes.txt`, run `design/webs/make.sh` to lay them out as boards, and `ios/check-webs.sh` checks every board. Trail in the app is an earthworm in fall soil, in the same old-print look (the web page keeps its plain one): its paintings are in `design/trail/`, cut out by `design/make-trail-art.py` and bent along the trail by `ios/BeeKingdom/Trail/TrailLook.swift`. Brick Smash (iPhone only, landscape) is a breakout game: 24 levels and a Daily raced on the family leaderboard; add a ball kind in `ios/BeeKingdom/Smash/SmashBalls.swift`, and `ios/check-smash.sh` plays every board headless to prove it can be cleared. `ios/check-sudoku.sh` and `ios/check-trail.sh` check that the Swift puzzle makers give the same puzzles as the web ones, so the Daily matches |
| `shared/` | `core.js` (storage, player, leaderboard client, toasts, confetti, sounds, update check) and `base.css` (colors, panels, tab bar, leaderboard) used by every game |
| `worker/` | The family leaderboard, a Cloudflare Worker shared by every game (built by Cloudflare from `wrangler.jsonc`) |
| `redirect-stub/` | The page for the old `Sudoku` repo, so btarcau.github.io/Sudoku/ forwards here |

## Adding a game

1. Make a folder with an `index.html` that loads `../shared/base.css` and `../shared/core.js`.
2. Keep its saved data under its own localStorage prefix (like `trail-…`). The player is shared (`tg-player`).
3. Add it to `GAMES` in `worker/leaderboard.js` with its levels, and send `game` with every leaderboard request (`TG.api` and `TG.lbUrl` do this).
4. Add a tile for it to `GAMES` in the top-level `index.html`.

Leaderboard admin (remove scores, rename or remove players): hold the four corner squares of the board, in Sudoku (9×9 only) or Trail. Renaming or removing a player applies to every game.

One name is one player. A new home-screen icon or another browser starts with empty storage and makes a new player id, so the leaderboard folds every player with the same name (ignoring case) into the first one, after each score and rename, and the app switches to that id.
