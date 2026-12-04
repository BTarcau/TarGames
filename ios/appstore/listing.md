# TarGames — App Store listing (draft)

Everything to paste into App Store Connect for version 1.0. Limits are Apple's.

## Name and subtitle

- **Name** (30): TarGames
- **Subtitle** (30): Sudoku, Trail and Bee Kingdom

## Promotional text (170)

Three family games in one app: Sudoku, the one-line puzzle Trail, and Bee Kingdom, a dice-and-meadows board game for 1 to 5 players. No ads, nothing to buy.

## Description (4000)

TarGames is a small collection of games made for one family and shared with yours. No ads, no purchases, no accounts to make.

BEE KINGDOM
A board game for 1 to 5 players. Roll your hive's dice, send bees out to the meadows, climb the claim tracks and claim the best flowers before the other hives do. Gather Nectar and Pollen, grow your hive from a Bud to a Kingdom, and be the first to 21 points.

- Play online, each on their own phone, with turn-based Game Center matches: take your turn when you have a minute.
- Pass and play on one phone around the table.
- Play solo against the Paper Nest, a wasps' nest with four strengths from Sleepy to Furious.
- 40 painted meadow cards in the style of an old botanical print, and 12 secret missions.
- A rules page and a short picture walkthrough before your first game.
- Leaderboards and achievements in Game Center.

SUDOKU
- Easy, Medium, Hard and Expert, plus 4×4 and 6×6 boards for kids.
- A Daily puzzle that's the same for everyone.
- Notes, and a Help button that explains the next move instead of just filling it in.
- Print a page of puzzles to solve on paper.

TRAIL
- Draw one path through every square, passing the numbers in order, without crossing a wall.
- Easy and Hard boards, and a Daily.

FOR THE FAMILY
- A shared leaderboard for the Daily puzzles and best times.
- Awards and stats for each game.
- VoiceOver labels, larger text, and Reduce Motion are supported in Bee Kingdom.

## Keywords (100)

sudoku,board game,dice,bees,family,puzzle,daily,path,turn based,multiplayer,solo,kids,hive,cards

## What's New (version 1.0)

The first version.

## Categories

- Primary: Games → Board
- Secondary: Games → Puzzle

## Age rating

Answer **None / No** to every content question (violence, gambling, mature themes, web access, user-generated content, messaging). Bee Kingdom's dice are a board-game mechanic, not simulated gambling. Result: **4+**.

## App privacy ("nutrition label")

Tracking: **No.** No ads, no analytics, no third-party SDKs.

Data collected (through the family leaderboard used by Sudoku and Trail):

| Data type | What it is | Linked to identity | Purpose |
| --- | --- | --- | --- |
| User Content → Gameplay Content | Puzzle times, mistakes, hints used | No | App Functionality |
| User Content → Other User Content | The player name typed into the app | No | App Functionality |

Game Center (matches, leaderboards, achievements) is run by Apple and isn't declared by the app. The same answers are in `ios/BeeKingdom/PrivacyInfo.xcprivacy`.

## URLs

- **Privacy Policy URL:** https://btarcau.github.io/TarGames/privacy.html (the page is `privacy.html` at the top of the repo; it goes live when pushed)
- **Support URL:** https://github.com/BTarcau/TarGames/issues, or the privacy page's contact line

## App Review notes

TarGames holds three games. Sudoku and Trail need no sign-in. In Bee Kingdom, "Pass and play" and "Solo vs. wasps" need no sign-in; "Play online" uses Game Center turn-based matches and needs a Game Center account (a sandbox account is fine).

Bee Kingdom is an original game: the theme, names, artwork, card text and sounds are our own. The paintings were made for this app and the sounds are synthesized.

## Screenshots

`screenshots-iphone-6.9/` — eight at 1320 × 2868 (the 6.9-inch size App Store Connect asks for), in order:

1. Bee Kingdom's start screen
2. The meadows on the table
3. Your hive, with the dice rolled
4. The winner
5. How to play
6. Sudoku
7. Trail
8. The home screen

iPad: the app is built for iPad too (landscape), so App Store Connect will also ask for 13-inch iPad screenshots. Either take those, or make the app iPhone-only before the first App Store version (it can't be removed from iPad after release).

## Before the public release (not needed for TestFlight)

- **The leaderboard is one family's.** Every copy of the app posts Sudoku and Trail scores to the same board, so strangers would appear on it, and the four-corner admin gesture would let anyone remove scores or rename players. Decide: keep the App Store version for family only (unlisted app link), give each family its own board (a family code), or leave the board out of the public version.
- The server's address (`sudoku-leaderboard.a1-stucco-invoicer.workers.dev`) is fine technically, but a tidier name wouldn't hurt.
