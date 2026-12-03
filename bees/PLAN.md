# Bee Kingdom — build plan (iOS app in Swift)

**Decided 2026-12-03:** Bee Kingdom will be a native iPhone app written in Swift (SwiftUI), for the App Store. The web pages in `bees/` and `design/` stay as the design prototype and card reference; the app is built in a new `ios/` folder.

Where things stand: Phases 0 and 1 are done. The app runs on the iPhone simulator with all 40 painted cards, in light and dark mode, and the rules engine plays whole games in tests. There are no game screens yet (Phase 2). Card points, powers and mission bonuses are blank until they're matched by card number from the photos of the original cards.

This Mac has what's needed: Xcode 27.2, Swift 6.4 and iPhone simulators. Each phase ends with something you can run on the simulator or your own iPhone. Phases 1–3 run on one phone with no network, so the rules get settled before online play makes bugs harder to find.

---

## Done before the switch to Swift

- Web Phase 0: `bees/index.html`, the menu tile, `cards.js` (all card data), `art.js` (drawn icons), the card gallery.
- The painted card look: `bees/meadow-card.css/.js`, 40 Canva paintings with whitened paper (`design/whiten-paper.py`), Latin names. These carry straight over to the app.

## Phase 0 — The app shell and the cards ✓ done 2026-12-03

- `ios/BeeKingdom.xcodeproj`: a SwiftUI iPhone app (iOS 18 and later), portrait, light and dark mode.
- Two parts, so the rules can be tested without the screens:
  - `BeeKingdomCore`, a Swift package: card data, rules, no UI.
  - The app target: screens, art, sounds, online play.
- **One source for the card data:** `bees/cards.json`, read by the app and turned into `cards.js` for the web pages by a small script, so the two never disagree.
- **Assets:** the 40 paintings in the asset catalog, the IM Fell English fonts bundled in the app (free to use under the SIL Open Font License) so nothing loads from the internet, icons redrawn as SwiftUI shapes or vector assets, the app icon.
- **The meadow card as a SwiftUI view** matching `design/meadow-card.html`: painting, side columns, name at the bottom, compact size for the table and full size on tap.
- A Cards screen with all 40 meadows and the Nectar/Pollen filter.

**Done when:** the app runs on the simulator and shows all 40 painted cards, looking like the web design.

**How it ended up:** `ios/BeeKingdom.xcodeproj` (open it in Xcode and press Run) and the `ios/BeeKingdomCore` package (`swift test` there). A build step copies `bees/cards.json` and the paintings from `bees/art/` into the app, so they live in one place. Edit card data in `bees/cards.json`, then run `python3 design/cards-to-js.py` to refresh the web's `cards.js`. The app icon is the straw skep in heather. Fonts are registered at launch from `ios/BeeKingdom/Fonts/`.

## Phase 1 — Rules engine (in `BeeKingdomCore`, no screens) ✓ done 2026-12-03

A pure state machine: `newGame(players:seed:)`, `legalActions(for:)`, `apply(_:) -> GameState`. Deterministic, with a seeded dice roller, so the same seed and moves always give the same game. Online play reuses it as is.

- Setup: deal meadows to the table, two missions per player (keep one), starting hive level, Nectar and Pollen.
- A turn: roll as many dice as your hive level allows, then use them one at a time, in any order.
  - Rerolls, paid in Nectar.
  - The Honey Press: two dice in, set a third to any face, once a turn.
  - Each face: fly a bee, gain Nectar, gain Pollen, Waggle Dance, Buzz, use a claimed meadow's power.
  - Growing the hive (pay the cost, gain a level: more dice, more bees, points).
- Claim tracks: a bee moves along a meadow's track with the matching dance; reaching the end claims it.
- Following: after each die the active player uses, every other player may pay Pollen to copy it once.
- End: someone reaches the target score → finish the round → missions scored → winner.
- Card powers: a small hook per card. Plain ones now; the odd ones in Phase 6.

**Tests:** Swift Testing, run with `swift test`: scripted games with known totals, plus thousands of random legal games to catch stuck states.

**Done when:** random games always finish with a winner and no illegal state.

**How it ended up:** `Engine` in `ios/BeeKingdomCore/Sources/BeeKingdomCore/`: `newGame(hives:seed:)`, `legalActions(in:for:)`, `apply(_:by:to:)`. The state (`GameState`) is a plain value that can be saved as JSON and sent to another phone; the dice come from a seeded generator kept inside it. `swift test` in `ios/BeeKingdomCore` runs a test per rule, a test per meadow power (40), plus 2,000 random games (400 for each of 1–5 players) that check after every move that no meadow is lost or doubled, resources stay between 0 and 7, and every game ends with a winner, and 200 more games that must use every one of the 40 powers. The random player plays aimlessly (it picks powers often and climbs tracks only a third of the time it can), so its games average 25–54 rounds and can run past 200; real games should be far shorter. Run the tests optimized, about 2 minutes: `swift test -c release -Xswiftc -enable-testing` (a plain `swift test` debug build takes about 12).

**Real card data (2026-12-03):** the stand-ins are gone. Points and track lengths come from `cards.json` (points follow track length: 1, 2, 3, 5, 7 for 1–5 steps), and `Engine` refuses a card file with blanks. The `power` text in `cards.json` is what players read; what each power does is in `MeadowPowers.table` in `Powers.swift`, keyed by meadow number. Powers that hold another action (Orange Grove, Linden Lane, Bee Balm Border, Pumpkin Patch, Poppy Meadow) can't reach another such power, so a chain always ends. Missions: the 12 in `cards.json`, each with its bonus; with 3 or more players, a tie for most (or fewest) gets the card's tie bonus. "First Light" goes to the first hive to reach 21, remembered by the engine.

Rule choices to check against the rulebook (each is one number or line in `Rules` or `Engine`):
- A reroll costs 1 Nectar and rerolls any of your unused dice. Following costs 1 Pollen.
- Meadows on the table: number of players + 2.
- Sip Nectar counts bees landed on Nectar flowers plus bees at home. Bees on claim tracks don't gather.
- A bee joining a claim track starts on step 0 and claims the meadow when it moves past the last step. Claiming sends every bee at that meadow home, everyone's.
- Growing the hive is paid all in Nectar or all in Pollen, adds bees at once and dice from your next turn.
- Followers decide one at a time in seat order after the active player.
- Ties: most meadows claimed, then most Nectar and Pollen left; still tied means a shared win.
- "Most" missions need at least one. A tie for most or fewest counts for everyone tied: the tie bonus with 3+ players, and the full bonus with 2 players (the card doesn't say).
- Perfect Balance needs at least one meadow of each kind (0 and 0 doesn't count).
- Hives don't have their own actions yet, so Tend the Garden only uses claimed meadows' powers.
- Landing on a flower may use that meadow's power right away (always-on powers do nothing when landed on).

Power choices where the original card is unclear:
- Conversions (Rosemary Hedge, Aster Ridge) are 1 for 1, any amount from 1 up.
- Thistle Hill pushes bees of two different other hives back 1 step each, so it does nothing in a 2-player game.
- Lilac Bush moves two of your own bees: one down a step, another up a step.
- "1 step up any track" (Apple Orchard) is your own bee.
- Yarrow Bank: the bee's steps come back as one resource of your choice.
- Lily of the Valley and Crocus Hollow count the hives that followed one of your dice this turn (each hive once).
- Linden Lane reuses one of your dice used this turn, not one spent in the Honey Press or set aside. Others can't follow the reused die, only the Garden die that used it.
- Cosmos Garden's reroll costs nothing.
- Borage Bed's discount applies only when no hive is smaller than yours (a tie for smallest counts).
- Push-backs only pick bees above the bottom step, and never go below it.
- Foxglove Glen only moves a bee to a track longer than its steps, so it doesn't claim on arrival.
- Rhododendron Walk: the other hives' bees are picked for them, the one closest to claiming its meadow (lowest-numbered on a tie). Phase 2 could let each hive choose.
- Calendula Bed puts the swapped meadow on the bottom of the deck. Taking it out of the game let random games run the deck dry and stall.
- Orange Grove: the others follow the action you chose, for free, instead of the Garden die. Powers that work on dice (Linden Lane, Goldenrod Ditch, Cosmos Garden, Mustard Field) only work on your own turn.

## Phase 2 — Playable on one phone (pass-and-play, for testing)

- The game screen: whose turn, score chips, the meadows on the table, your dice and the comb, Honey Press, your hive mat.
- Tap a die → pick its action → pick the target. Undo inside the current die.
- The follow sheet with its countdown.
- "Hand the phone to…" between turns so missions stay hidden.
- End screen with scores and missions revealed.
- Haptics on dice and claims.

**Done when:** a full 2–4 player game plays start to finish on one iPhone. This is the version to play at the table against the real cards to catch rule mistakes.

## Phase 3 — Card numbers and the solo Paper Nest

- ✓ Points, powers, track lengths, mission bonuses and hive levels filled in `cards.json` from the original cards (2026-12-03).
- ✓ Each card's power written (`MeadowPowers` in `Powers.swift`) with a test for it (`PowerTests.swift`).
- The Paper Nest (solo wasps), played automatically with a short animation.

**Done when:** no blanks left, and a solo game against the Paper Nest plays through.

## Phase 4 — Online play, each player on their own iPhone

Recommended: **Game Center** (Apple's GameKit). It needs no server of our own: you invite family from the app or through Messages, and it handles matchmaking and sending moves between phones.

- One phone (the host) runs the rules engine and rolls the dice; the others send their choices and get the new game state back.
- Each phone only gets its own missions.
- Following across phones: after each die, the others get the follow sheet with a timer.
- Reconnect: a phone that drops can rejoin; if the host leaves, another phone takes over from the last state.
- Turn nudges: "Your turn" sound and haptic; a notification if the app is in the background.

The other choice is our own Cloudflare server, like the family leaderboard. It would keep games alive when phones drop, but it needs the rules written a second time in JavaScript.

**Done when:** three iPhones on different networks play a full game, including someone closing the app mid-turn and coming back.

## Phase 5 — Awards, stats and leaderboard

- The 15 awards, checked at game end by the engine, shown on an Awards screen and also as Game Center achievements.
- Stats: games, wins, best score, favorite hive, meadows claimed.
- A Game Center leaderboard (wins, best score; solo vs the Paper Nest as its own board).

## Phase 6 — Polish

- Animations: dice rolling, bees flying to meadows, track steps, the claim, confetti for the winner.
- Sounds, a first-game walkthrough and a rules screen.
- Accessibility: VoiceOver labels, Dynamic Type for the text outside the cards, color-blind-safe Nectar/Pollen (shape and color), Reduce Motion.
- Balance tweaks from real games.

## Phase 7 — TestFlight and the App Store

- Apple Developer Program membership ($99 a year), in your name.
- TestFlight builds for the family to try before release.
- App Store listing: name check, screenshots, description, privacy details (Game Center only, no tracking), age rating.
- App Review: the game is our own theme, art and names; only the rules ideas come from the board game you own.

---

### Open questions to settle along the way

1. Target score to end the game, and whether it changes with player count (take from the original).
2. Follow timer length on phones (8–10 s is a guess).
3. Game Center or our own server for online play (recommendation above).
4. Does everyone in the family have an Apple ID with Game Center, and an iPhone? (Android players couldn't join.)
5. Should the web version of Bee Kingdom stay in the TarGames menu, or come out once the app exists?
6. iPad support, or iPhone only?
