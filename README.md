# TarGames

A small suite of family games in a native app for iPhone, iPad and Mac. The games used to run in the browser too; those pages were taken down in December 2026 and are in git history. Comments in the Swift code that name `sudoku/`, `trail/` or `shared/` mean those old pages.

| Folder | What it is |
| --- | --- |
| `index.html`, `404.html` | What btarcau.github.io/TarGames/ and its old game addresses show now: TarGames is an app. The two are the same page |
| `privacy.html` | The privacy page the App Store listing links to: keep it at this address |
| `bees/` | Bee Kingdom's card data (`cards.json`) and paintings, which the app copies in when it's built, its plan (`PLAN.md`), and `card-gallery.html`, which shows the whole card set |
| `ios/` | The native iPhone app, TarGames: a home screen with Sudoku, Trail, Webs, Brick Smash, Glass Points, Flutterby and Bee Kingdom inside, all in Swift. Flutterby is a tile game of matching colors and shapes, in Bee Kingdom's look, against computers, on one shared phone or online through Game Center; `ios/check-flutterby.sh` checks its rules and its online games, and `ios/flutterby-online-peer.sh` plays the other seats of a simulator game started with `-localOnline`. It also plays on an Apple TV: the `FlutterbyTV` scheme (`ios/FlutterbyTV/`, sharing files in `ios/BeeKingdom/Flutterby/`) shows a code, then the scores and the table, and runs the game; phones on the same Wi-Fi join with the code and hold their own tiles. The phone is a blank pad that glows in the player's color on their turn: the tile they drag over it moves on the TV. There is no server: they find the TV by Bonjour (`FlutterbyWire.swift`). Debug builds of the iPhone app show the TV's screen with `-flutterby-tv`, and `ios/flutterby-tv-peer.sh` sits computer players down at it. Webs is a theme-word search in Bee Kingdom's old-print look, with three levels and a Game Center leaderboard for each (`webs.easy`, `webs.medium`, `webs.hard`): add themes to `design/webs/themes.txt`, run `design/webs/make.sh` to lay them out as boards, and `ios/check-webs.sh` checks every board. Trail in the app is an earthworm in fall soil, in the same old-print look: its paintings are in `design/trail/`, cut out by `design/make-trail-art.py` and bent along the trail by `ios/BeeKingdom/Trail/TrailLook.swift`. Brick Smash (iPhone only, landscape) is a breakout game: 24 levels and a Daily raced on the family leaderboard; add a ball kind in `ios/BeeKingdom/Smash/SmashBalls.swift`, and `ios/check-smash.sh` plays every board headless to prove it can be cleared. `ios/check-sudoku.sh` and `ios/check-trail.sh` check that the Daily puzzles haven't changed (see below) |
| `worker/` | The family leaderboard, a Cloudflare Worker shared by every game (built by Cloudflare from `wrangler.jsonc`) |

## The puzzle checks

`ios/check-sudoku.sh` and `ios/check-trail.sh` compare the app's puzzles with `expected.txt` in `ios/checks/sudoku/` and `ios/checks/trail/`. Those lines were made by the web versions' puzzle code before it was removed. A difference means the Daily changed, and people on different versions of the app would race on different puzzles.

## Adding a leaderboard for a game

Add the game to `GAMES` in `worker/leaderboard.js` with its levels, and name it in every request (`TGLeaderboard` in the app does this).

One name is one player. A new phone starts with empty storage and makes a new player id, so the leaderboard folds every player with the same name (ignoring case) into the first one, after each score and rename, and the app switches to that id.
