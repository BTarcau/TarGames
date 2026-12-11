# Bee Kingdom — build plan (iOS app in Swift)

**Decided 2026-12-03:** Bee Kingdom will be a native iPhone app written in Swift (SwiftUI), for the App Store. The web pages in `bees/` and `design/` stay as the design prototype and card reference; the app is built in a new `ios/` folder.

Where things stand: Phases 0–3 are done; Phase 5 (awards, stats, Game Center achievements and leaderboards) is done; Phase 6 (polish) is done bar balance from real games: animations, confetti, sounds, the rules screen, the first-game walkthrough and the accessibility pass are in. Phase 4 (online play) is built and tested on simulators; a first game on real devices (an iPhone and an iPad, through Game Center) worked; a fuller test with three players is still to come (see Phase 4). The app runs with all 40 painted cards, in light and dark mode; pass-and-play, solo against the Paper Nest and online play each on their own iPhone.

**Decided 2026-12-03:** the iPhone app ships as **TarGames**, with Bee Kingdom as one game inside it (Sudoku and Trail may join later). Bundle ID `com.targames.app` on the Ben Tarcau developer team (T5C5GL2LW4), App Store Connect record "TarGames" (SKU `targames`) with Game Center on.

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
- A reroll rerolls any of your unused dice. The first each turn is free (as in the rulebook, settled 2026-12-03); after that each costs 1 Nectar. Following costs 1 Pollen.
- A hive has at most one bee on each flower and one on each claim track (settled 2026-12-03, as in the rulebook); other hives' bees can share them, and one bee on a meadow's flower plus one on its track is fine.
- A flying bee must change meadows (as in the rulebook, 2026-12-03): it can't fly from a meadow's flower up onto that meadow's claim track, or from the track down to its flower. It can fly straight to any other meadow's flower or track, or home; it doesn't have to go home first. When more than one bee could make a move, the app always asks which.
- Meadows on the table: number of players + 2.
- Sip Nectar counts bees at Nectar meadows, on the flower or on the claim track, plus bees at home; Dust Pollen counts bees at Pollen meadows the same way (settled 2026-12-09, as in the rulebook: "on, or orbiting"). Before that, bees on claim tracks didn't gather.
- A bee may join a claim track and climb it later in the same turn (checked against the rulebook 2026-12-09: no limit).
- Ties: most meadows claimed, then the highest hive level, then the most Nectar and Pollen left, then a shared win (hive level added 2026-12-09, as in the rulebook).
- A bee joining a claim track starts on step 0 and claims the meadow when it moves past the last step. Claiming sends every bee at that meadow home, everyone's.
- Growing the hive takes a Tend the Garden die (settled 2026-12-03, as in the rulebook; it was a free action before): the die either grows the hive or uses a claimed meadow's power. Others may follow it to grow their own hive. It's paid all in Nectar or all in Pollen, adds bees at once and dice from your next turn.
- Followers decide one at a time in seat order after the active player.
- Ties: most meadows claimed, then most Nectar and Pollen left; still tied means a shared win.
- "Most" missions need at least one. A tie for most or fewest counts for everyone tied: the tie bonus with 3+ players, and the full bonus with 2 players (the card doesn't say).
- Perfect Balance needs at least one meadow of each kind (0 and 0 doesn't count).
- A hive's only action is growing, through a Tend the Garden die; hives have no other powers.
- Landing on a flower may use that meadow's power right away (always-on powers do nothing when landed on).

Power choices where the original card is unclear:
- Conversions (Rosemary Hedge, Aster Ridge) are 1 for 1, any amount from 1 up.
- Thistle Hill pushes bees of two different other hives back 1 step each, so it does nothing in a 2-player game.
- Lilac Bush moves two of your own bees: one down a step, another up a step.
- "1 step up any track" (Apple Orchard) is your own bee.
- Yarrow Bank: the bee's steps come back as one resource of your choice.
- Lily of the Valley and Crocus Hollow count the hives that followed one of your dice this turn (each hive once).
- Linden Lane reuses one of your dice used this turn, not one spent in the Honey Press or set aside. Others can't follow the reused die, only the Garden die that used it.
- Cosmos Garden's reroll costs nothing and doesn't use up the turn's free reroll.
- Borage Bed's discount applies only when no hive is smaller than yours (a tie for smallest counts).
- Push-backs only pick bees above the bottom step, and never go below it.
- Foxglove Glen only moves a bee to a track longer than its steps, so it doesn't claim on arrival.
- Rhododendron Walk: the other hives' bees are picked for them, the one closest to claiming its meadow (lowest-numbered on a tie). Phase 2 could let each hive choose.
- Calendula Bed puts the swapped meadow on the bottom of the deck. Taking it out of the game let random games run the deck dry and stall.
- Orange Grove: the others follow the action you chose, for free, instead of the Garden die. Powers that work on dice (Linden Lane, Goldenrod Ditch, Cosmos Garden, Mustard Field) only work on your own turn.

## Phase 2 — Playable on one phone (pass-and-play, for testing) ✓ done 2026-12-03

- The game screen: whose turn, score chips, the meadows on the table, your dice and the comb, Honey Press, your hive mat.
- Tap a die → pick its action → pick the target. Undo inside the current die.
- The follow sheet with its countdown.
- "Hand the phone to…" between turns so missions stay hidden.
- End screen with scores and missions revealed.
- Haptics on dice and claims.

**Done when:** a full 2–4 player game plays start to finish on one iPhone. This is the version to play at the table against the real cards to catch rule mistakes.

**How it ended up:** Play → **New game · pass and play**: 2–4 players, a name and a hive each. Every screen is driven by the engine's `legalActions`, so the app never offers a move the engine wouldn't take. The screens are in `ios/BeeKingdom/Game/`:
- `GameSession.swift`: the game on this phone: engine state, player names, who's holding the phone, one step of undo, a short "What happened" log. Saved to the app's Application Support folder after every move; the Play screen shows **Carry on** for a saved game. A restored game always asks to hand the phone over first.
- **Hand the phone to …** (`SetupScreens.swift`) before each mission pick, each turn, and each follow decision, so missions stay hidden. On a follow, the hand-over screen also has "… passes", so nobody has to take the phone just to pass.
- The table (`GameScreen.swift`, `HiveMat.swift`): whose turn, a score chip per hive, the meadows as compact cards with bee tokens on the flower and on the claim track under each card, the dice and the comb, Reroll, Honey Press, Undo, End turn, the last few log lines, and the hive of whoever holds the phone (level, bees, Nectar and Pollen 0–7, claimed meadows, a tap-to-show mission, and Grow buttons with what each would cost).
- Tap a die → a sheet of choices, one step at a time (which bee → where → which power target), with Back between steps. Each final choice shows what it would do ("+2 Nectar · claims Lavender Rows"), worked out by trying the move on a copy of the state. `Describer.swift` words each kind of power choice ("from Mia", "turn 2 Pollen into Nectar", "use the Fly die again: …"), describing landing powers from where the bee has just landed; a kind of choice added to the engine later still shows up, read from the engine's value, just in plainer words. Debug builds launched with `-describe-powers` play random games and print a sample choice for each of the 40 powers.
- Undo takes back your last die, Honey Press or grow while that reveals nothing new (no dice rolled, no meadow dealt, and no one could follow it). After a follow or a reroll there's no undo.
- Following: after each die, every player the engine lists gets the follow sheet in turn (Pass, or the choices for copying it), showing the price the engine sets (free after Orange Grove, 2 Pollen against Sunflower Field). There's no countdown on one phone, since everyone waits for the hand-over anyway; the timer comes with online play.
- End screen (`EndScreen.swift`): the winner, each hive's score split into hive, meadows and mission, every mission shown as met, tied for (the tie bonus) or not met, leftovers, and a note when the tiebreaker decided it or the win is shared.
- Haptics on rolls, claims and the win; the dice wobble when rolled unless Reduce Motion is on. VoiceOver labels on dice, meadows, score chips and buttons; text outside the cards follows Dynamic Type (score chips go to one column at the largest sizes).

For testing, the ⋯ menu in Debug builds can play 5 turns or the rest of the game at random, and the app takes `-demo game|mid|end` (with `-players 2…4`) as launch arguments to open straight into a game.

## Phase 3 — Card numbers and the solo Paper Nest

- ✓ Points, powers, track lengths, mission bonuses and hive levels filled in `cards.json` from the original cards (2026-12-03).
- ✓ Each card's power written (`MeadowPowers` in `Powers.swift`) with a test for it (`PowerTests.swift`).
- ✓ The Paper Nest (solo wasps), played automatically with a short animation (2026-12-03).

**Done when:** no blanks left, and a solo game against the Paper Nest plays through.

### The Paper Nest: solo rules (from the original's solo rules page and its four rival mats)

Setup is a two-player game (number of players + 2 = 4 meadows on the table), with the nest as the second hive: no mission, 0 Nectar, 0 Pollen, all 4 wasps at the nest, on the bottom level of its nest track. You pick how strong it is. You go first, and take your turns as usual.

**The wasps' turn.** The nest rolls as many dice as its level shows, **one at a time**, and each die does its wasp action straight away:
- **Fly:** one wasp leaves the nest for the bottom step of the claim track of the first meadow on the table (in table order) that has no wasp on it. Wasps never land on flowers.
- **Waggle Dance / Buzz:** every wasp on a track of that kind climbs a step. A wasp climbing off the top claims the meadow for the nest, as a bee would: everyone at that meadow goes home and a new meadow is dealt.
- **Sip Nectar / Dust Pollen:** the nest gains 1 of it for each wasp at the nest. (The nest makes both, unlike a hive, which only sips Nectar at home.) Wasps out on claim tracks don't gather: the solo rules say the rival gathers "just as if it were a player", but Ben chose on 2026-12-09 to keep the wasps as they are, though bees on tracks now gather.
- **Tend the Garden: a raid**, which depends on the nest's level (table below).
- A die that would do nothing (Fly with no wasp at home or no free meadow, a climb with no wasp on that kind of track, a gather with the store full or every wasp out, a raid with nothing to take) is **put aside**: it does nothing and can't be followed.

**End of the wasps' turn.** If the nest's Nectar is full it grows a level and its Nectar goes back to 0; growing past the last level reaches the top and **the wasps win**. Then, if its Pollen is full, the **swarm** comes out: it acts out the strength's listed faces in order (they aren't rolled), and its Pollen goes back to 0.

**You against the wasps.**
- Before a wasp die acts, you may pay **1 Nectar and 1 Pollen** to make it roll again, as often as you can pay.
- You may **follow one** of the first **3** wasp dice to act each turn, for **1 Pollen**, as you'd follow a hive.
- The wasps never follow your dice.
- Your claims send wasps home; your push-back powers can push wasps; powers that take from or borrow from "another hive" can use the nest.

**Winning.** The first to reach **21** points wins **at once**: you (hive level + meadows + mission), or the nest (its level's points + the meadows it has claimed). The wasps also win by reaching the top of the nest track. If the meadows run out first, the higher score wins (your mission counts; ties use the usual tiebreaker).

| Strength (original mat) | Store | Points by level | Dice by level | Swarm | Raids by level, bottom to top |
|---|---|---|---|---|---|
| Sleepy (Easy) | 7 | 0 1 2 4 6 | 4 4 4 5 6 | Fly, Sip Nectar | you lose 1 Nectar · you lose 1 Pollen · nest +1 Nectar · nest +1 Pollen · one of your bees slips 1 step |
| Busy (Medium) | 6 | 0 1 3 5 7 | 4 4 5 5 6 | Raid, Fly, Fly | you lose 1 Pollen · wasps take 1 Nectar · wasps on Waggle Dance tracks climb · wasps on Buzz tracks climb · wasps take 1 Pollen |
| Angry (Hard) | 6 | 0 2 4 6 9 | 4 4 5 6 6 | Sip Nectar, Raid, Sip Nectar | nest +2 Nectar · nest +1 Nectar +1 Pollen · wasps take 1 Nectar and 1 Pollen · one of your bees slips 1 step · every wasp at the nest flies out |
| Furious (Epic) | 5 | 0 3 6 8 10 | 4 5 5 6 6 | Fly, Buzz, Waggle Dance, Raid | wasps take 1 Nectar · wasps take 1 Pollen · one of your bees slips 2 steps · wasps take 1 Nectar and 1 Pollen · every wasp at the nest flies out |

All of it is in `cards.json` → `paperNest` (the nest-level names Stalk, Cup, Cone, Globe, Lantern and the top, Swarm, are ours).

Choices where the original is unclear (each is one line or number in `Solo.swift` or `cards.json`):
- How the original's resources and actions map to ours: its two resources are Nectar and Pollen (the first one grows the nest, the second sends the swarm), "move a ship" is Fly, its two colony tracks are Waggle Dance (the gear icon) and Buzz (the leaf), "utilize" is the raid. Swap dance and buzz in the Busy raids and the Furious swarm if they read the other way round.
- The nest gathers 1 for each wasp at the nest, for both Nectar and Pollen, following our "bees at home sip Nectar" rule.
- "Regress a ship" picks your bee closest to claiming its meadow (lowest-numbered on a tie), like Rhododendron Walk, and never below the bottom step. The Furious mat's double arrow is read as 2 steps for one bee (not 1 step for two bees).
- A die is "unusable" whenever it would change nothing (the original names only an empty galaxy and a full store); a raid with nothing to take is put aside too.
- Rerolling is offered only for a die that can act; a put-aside die is never offered.
- The swarm's faces are acted out, not rolled, so they can't be rerolled or followed; if they fill the store again, the end-of-turn check runs again (Nectar first).
- The 21-point race ends the game at once for either side (the original says "instantly"), so there's no final round in solo; your mission is added to your score but the win was already decided by reaching 21.
- "Most"/"fewest" missions compare you with the nest (it counts as the other hive; a tie gets the full bonus, as with 2 players). Borage Bed's "smallest hive" ignores the nest, whose levels aren't hive levels.
- Thistle Hill needs two other hives, so it does nothing in solo.

**How it ended up:** `Solo.swift` in the engine. `Engine.newSoloGame(hive:strength:seed:)` puts the nest in seat 1 as a hive with `nestStrength` set, so claims, push-backs and missions treat it like another hive; its wasps are its "bees" (`.home` or `.track`). `GameState.solo` holds the seats and `log`, the `NestEvent`s of the wasps' latest turn. The nest's turn plays itself inside `apply` from the seeded dice, stopping only for your choices: the new phase `Phase.waspDie` with `.rerollWasp` / `.letWaspGo`, and the usual `.following` with `.follow` / `.pass`. `GameResult.solo` says how it ended (`nestTopped`, `nestReachedTarget`, `youReachedTarget`, `outOfMeadows`) and `nestWon` who won. `Engine.replay(_:on:)` applies one event to a state, so the app can step the table through the wasps' turn, and `Engine.followed(_:by:in:)` gives the state after a follow without the rest of the wasps' turn (so the follow preview doesn't give away dice). `SoloTests.swift`: a test for each wasp rule, one that replaying the events always lands where the engine did, and 400 random solo games (100 per strength) with the state checked after every move. The aimless random player loses nearly every game (the wasps win in 9–13 rounds), so the strengths still need balancing against real play.

In the app: Play → **Solo vs. wasps** (name, hive, nest strength) → keep a mission → play; no hand-over screens. The **nest panel** under your score shows its points, the nest track (lit to its level, the red Swarm at the top), its Nectar and Pollen store, the wasps at home, and the raid at its level, with an ⓘ for the solo rules. Wasp tokens (`WaspToken` in `GamePieces.swift`, nest color #e8c23a) sit on the meadows' claim tracks. On the wasps' turn the screen scrolls up to the nest and plays each event in turn (dice rolling into the comb, wasps flying from the nest to a meadow, climbing, claiming, your Nectar going, the nest growing); a tap anywhere skips to the end, and with Reduce Motion the steps fade instead of moving. The "What happened" lines for it appear when it has played out (VoiceOver reads them). A wasp die you can pay to reroll gets a sheet with what it will do ("Now: the nest +4 Nectar"). Asking before ending a turn with dice left uses `PaperConfirm` (a paper card in the game's look, in `GamePieces.swift`) instead of the system dialog. The end screen says "The wasps win" (and why) or "You beat the wasps!", with your mission revealed. Debug: `-demo solo|solo-mid|solo-end` with `-strength 0…3`, and the ⋯ menu's random play works in solo.

## Phase 4 — Online play, each player on their own iPhone

**Rebuilt again 2026-12-10: Game Center for turns, our server for watches only.** The Dec 8 server log worked, but it gave up everything Game Center does for free (invites through Messages, "your turn" notifications, reminders, turn timeouts, Apple keeping the game). Game Center's one problem was watches: only the phone holding the turn can write the match, and the exchanges used to send watch changes from the other phones got stuck. So the two are now kept apart:

- **Turns go through Game Center turn-based matches**, as in the Dec 3 version below: the phone whose decision it is runs `OnlineHost`, applies the move and passes the turn on. The match data is `OnlineMatch` version 2 (state, names, the last moves, the clock, the join code); a newer save than the app knows is refused. **No exchanges are used.** Old matches (version 1, or the Dec 8 log games) are left and taken off the list on sign-in; they aren't carried over.
- **Online games are watch games only.** Following is done with watches, never by handing the game to each other phone. A watch online is **used up when it goes off** (`GameState.watchesUsedUp`): its owner pays the Pollen, it happens, and the watch is gone. Pass-and-play and solo keep watches as before (they stay set).
- **The watch server** (`worker/bees.js`, a Durable Object per Game Center match): keeps each player's watch with a version number, the news for each player, and the end-game vote. Any phone can set or clear its own watch at any time, even during someone else's turn, because the server, not the match, holds it. A phone takes its seat once, proving who it is with Game Center's identity-verification signature, and gets a seat key.
- **When a die is used**, the holder's phone fetches the watches, works out which go off (`OnlineHost.firesIf`), and **claims** them with their versions. If a watch was changed in the meantime the claim is refused with the new watches and the phone tries again. Then the move is applied with those watches and saved to Game Center. A claim clears the watch and leaves news for its owner: "Ann's die set off your watch: … Set another while you have the Pollen." The owner also gets a push if they're away.
- **If the watch server can't be reached** (a few seconds of retries, 4 s each), the die is used with **no watches going off**, the phone says so, and the move is noted in `OnlineMatch.unwatched`.
- **"Your watch went off"**: a card that comes up before anything else on the table, live when the owner is in the game watching the others play, or the next time they open it. It says what happened and the Pollen left, with **Set a new watch** (if they can pay for one) or **Not now**. Shown news is cleared on the server.
- **Live updates:** an open game keeps a WebSocket to the watch server; each message carries the current watches, and a "match" message (sent after every Game Center save) makes the other phones reload the match. The server is also checked every 20 s (every 5 s if the socket is down). Game Center's own turn events still arrive as before.
- **Time limits:** a turn waits 24 hours (Game Center's turn timeout); after that the game plays for the player. With no follow hand-offs, there's no separate follow limit. The phone holding the game also passes its own player's turn once the time is up, as the on-screen countdown says.
- **Joining:** invite family through Game Center (or Messages), or start with a 5-digit join code. The starter picks their hive; **the others get the next hives in order** (Game Center gives no chance to pick one when joining).
- **Ending early:** asking and agreeing go through the watch server (`/vote`), so anyone can answer at any time; the holder ends the game when everyone still in has agreed.
- **Pushes** from the watch server (a watch went off, someone asked to end) need the Worker secrets `APNS_KEY`, `APNS_KEY_ID` and `APNS_TEAM_ID`; without them it all works, just without those pushes. "Your turn" and reminders come from Game Center. When a turn reaches a phone whose app is still running in the background, Game Center hands it to the app instead of showing a banner (on build 10 only the icon number changed), so the app then shows its own "your turn" notification (`OnlineHub.notifyTurn`). If Game Center signs in after the app stopped waiting (10 s), it starts listening for turns then. From build 12 the watch server pushes "your turn" as well: the phone that passes the turn tells it who is next (`/moved` with `next` and `text`), and it pushes to that seat's phones with the same notification id as the app's own, so the two never stack. It needs the same three secrets, and reaches only players whose phone has opened the game once (that is when it takes its seat and gives its push token).
- **Testing on the Mac:** run the Worker with `npx wrangler dev --port 8787 --var BEES_TRUST_PLAYERS:1` (skips the Game Center proof) and launch simulators with `-localOnline Name -beeServer http://127.0.0.1:8787`, plus `-autoStart 2 -autoCode 4242` on one and `-autoJoin 24242` on the other; `-onlineAutoplay` plays random moves and keeps a watch set, `-shortLimits` makes turns wait 45 s, `-autoOpen` reopens the game. On 2026-12-10 two simulators played full games this way (up to 433 moves, with 20 and 14 watches going off).
- **Only on real iPhones:** Game Center sign-in and the identity proof, invites, the join code, notifications and Game Center's timeouts.

The notes below describe the first Game Center version (2026-12-03). Turns work the same way again, but following is now done with watches only.

**Done when:** three iPhones on different networks play a full game, including someone closing the app mid-turn and coming back.

**Decided 2026-12-03:** Game Center turn-based matches (no server of our own). Play is turn-based: each player plays whenever they get the notification, rather than everyone at once with a few-second follow timer. Follows are decided **after the turn** and wait **5 hours**; a turn waits **24 hours**; then the game passes for that player. Players can send a reminder (Game Center) or a text. Solo stays playable offline while online games are saved.

**How it ended up:**

- **Rule change: following online.** Asking every other phone after each die would mean up to nine hand-offs a turn, so online the active player plays their whole turn first. Then each other player, **in seat order after the active player**, decides on all of that turn's dice in one go: die by die, in the order they were used, seeing each result before the next. The next turn starts when the last follower is done. Followers still pay each die's own price (Sunflower Field's 2 Pollen, free after Orange Grove), and someone who can't pay or has nothing to do is skipped. Lily of the Valley and Crocus Hollow (gain 1 for each hive that followed you this turn) pay out once the follows are in. Because followers decide one after another, the engine never has to merge choices made at the same time: each follower sees the earlier followers' results, as at the table. Pass-and-play and solo keep the old rule (follow after each die).
- **Follow rule is picked per game (2026-12-03).** Starting an online game now has a **Following** choice: **After each die** (the default, as at the table and in pass-and-play: the game goes to each other phone after every die, so more hand-offs) or **After the turn** (the rule above). It's saved in the game (`OnlineFollows.eachDie`); online games from before the choice follow after the turn.
- **Ending a game early (2026-12-03, simplified the same day).** Anyone can **Ask everyone to end the game** from the game menu at any time, and the others see **Agree to end / Keep playing** whenever they open the game. Only the phone holding the game can save it, so an ask or answer made on another phone waits there and goes in the next time the game reaches it (the bar says so). When everyone still in has agreed (players who left don't count), the game closes on every phone and is removed from everyone's list (Game Center records it as tied and it doesn't count in the awards), ready to start a new one. One "keep playing" drops the request. In `OnlineMatch.endVote` / `endedEarly`, `OnlineHost.proposeEnd` / `answerEnd`, `OnlineGame.pendingEnd` and `OnlineHub.erase`. Debug builds: `-autoEnd` makes autoplaying test players ask and agree; two simulators ended and removed a game that way.
- **Engine** (`Online.swift` in BeeKingdomCore): `Engine.newOnlineGame` turns the rule above on (`GameState.online`). `Engine.view(_:for:)` is the game as one seat may see it: the other players' missions and mission choices are hidden until the end, and so are the deck's order and the dice to come. `OnlineHost` is the phone running the game: it takes a `SeatMove` from a phone and turns it down if it's for another seat (`notYourSeat`), made on an old state (`stale`, so a move sent twice isn't applied twice), not that seat's decision or not legal; `passIfLate` makes the decision for a player whose time ran out (`Engine.defaultAction`: keep the first mission, end the turn, pass on the follow), and counts it in `timeouts`. `OnlineMatch` is everything saved with the match (state, names, the last 40 moves, the clock, the join code), compressed to about 2–4 KB, well under Game Center's 64 KB.
- **Who runs the game:** with Game Center's turn-based matches the host is whoever's decision it is: their phone applies the move, then hands Game Center's turn to the next decider with the time left as Game Center's turn timeout. If the time runs out, Game Center gives the turn to the next seat, whose phone passes for the late player and carries on. So "the host leaves" needs no hand-over: the last state is always on Apple's servers, and any phone that gets the turn takes over from it. A player who quits is passed for at once.
- **Tests** (`OnlineTests.swift`): hidden missions (and that the seat view offers exactly the same choices as the full game), acting for another seat or out of turn, stale moves, following after the turn in seat order, skipping a follower who can't pay, Lily of the Valley paying after the follows, the time limits, the match data's size, saved games from before Phase 4 still loading, and 300 random 2–4 player games played the way phones do: each move from the deciding phone's seat view, the host rebuilt from the saved match data every move, with moves from the wrong phone, repeated moves and timed-out decisions mixed in. All 74 engine tests pass (`swift test -c release -Xswiftc -enable-testing`).
- **App** (`ios/BeeKingdom/Online/`): "Play online · each on their phone" on the Play screen opens the online lobby: start a game (2–4 players, your hive) and **invite family** with Game Center's invite screen (which can send the invite through Messages), or **start with a join code** (5 digits: the player count, then Game Center's player group; the others type it under **Join with a code**). Your online games are listed with "Your move" first, and a "Your move" button appears on the Play screen. Each phone shows only its own hive mat and mission, with no "Hand the phone to …" screens. While others pick missions, a waiting screen shows who has picked. On the table a bar says who the game is waiting on and how long until it passes for them, with **Remind** (a Game Center reminder notification) and **Text** (the share sheet, for Messages); the score chips show each player's state (you, has the game, played 5 minutes ago, invited, seat open, left). The follow sheet shows "Die 2 of 3 from Ann's turn" and a countdown. When it becomes your turn with the app open: a sound and a haptic, and VoiceOver says so; in the background, Game Center's own notification ("Mia, it's your turn in Bee Kingdom."). Online games aren't kept in the pass-and-play save: Game Center keeps them, and the list is cached in `bee-kingdom-online.json` so it shows offline. "Quit this game" (with a paper confirmation) leaves for good; the others carry on and the game passes for you.
- **Testing without Game Center:** debug builds in the simulator can use a test link instead of Game Center (`-localOnline Name`): simulators on one Mac share a folder that acts like Game Center's turn-based matches, timeouts included. `-onlineAutoplay` plays random moves on that phone's decisions, `-shortLimits` makes follows wait 20 s and turns 45 s, and `-autoStart 3 -autoCode 4242` / `-autoJoin 34242` / `-autoOpen` start, join or reopen a game. With three simulators (Ann, Mia, Sam) a full 3-player game played to the end (569 moves, 40 rounds); Mia's app was closed in the middle of her turn, the game passed for her when her time ran out and carried on, and when her app reopened she picked the game up again. Screens were checked in light and dark mode on the iPhone 17 Pro Max and iPhone 17.
- **Only on real iPhones (not testable here):** Game Center sign-in, inviting through Game Center and Messages, joining with a code through Game Center's matchmaking (player groups), "your turn" and reminder notifications, the app opening the game from a notification, Game Center's turn timeouts, and phones on different networks. The checklist is below.

**To try on real iPhones** (needs the sandbox test accounts or the family's own Apple Accounts, and each iPhone registered on the developer team by plugging it into the Mac once, or TestFlight):
1. Install the app from Xcode on three iPhones (or two iPhones and the iPad), each signed in to Game Center in Settings.
2. On one, Play online → 3 players → Invite family; invite the other two (by Game Center name, or through Messages). Also try Start with a join code on a fresh game and join from the others.
3. Play a few rounds: each player should get a notification when it's their turn or their follows, and Remind should reach the other phone.
4. Close the app on one phone in the middle of its turn, then open it again and carry on; and leave one phone closed past a follow's 5 hours to see the game pass for it (or build with `-shortLimits` set in the scheme to try it in a minute).
5. Put one phone on mobile data and the others on Wi-Fi.

**Real-device test, 2026-12-03:** an online game between the iPhone 18 Pro Max (Bee One) and Lilly's iPad (Bee Two), signed in to Game Center with sandbox accounts and installed from Xcode, worked. Still to try: a third player, the join code, the 5-hour pass and a phone on mobile data.

## Phase 5 — Awards, stats and leaderboard ✓ done 2026-12-03

- The 15 awards, checked at game end by the engine, shown on an Awards screen and also as Game Center achievements.
- Stats: games, wins, best score, favorite hive, meadows claimed.
- A Game Center leaderboard (wins, best score; solo vs the Paper Nest as its own board).

**How it ended up:**

- **Engine** (`Record.swift` in BeeKingdomCore): `Awards.earned(in:seat:engine:hour:)` checks one finished game; `PlayerRecord` keeps the stats (games, wins, best and average score, best run of wins, meadows claimed, favorite hive, solo and online records) and the awards with the date each was first earned. A game is counted once by its id, so an online game that's opened again isn't counted twice. Clean Sweep comes from the run of wins. Tests in `RecordTests.swift`; all 83 engine tests pass.
- **Whose record:** the phone owner's. In solo that's you; online, your own seat; in pass-and-play, the seat with the name the owner typed for themselves (the first seat if none matches). Other players at the table aren't tracked on this phone.
- **Award changes:** Full Hive House is now "Win a game with 4 players" (the game goes up to 4). TarGames Champion stays on the list but can't be earned until Sudoku and Trail are in the app.
- **App:** `RecordStore.swift` saves the record (`bee-kingdom-record.json`). The end screen shows "New award" with each award earned for the first time. The Awards tab starts with "Your games" (the stats) and lists earned awards first, with the date. Debug builds count a `-demo end` / `-demo solo-end` game, so these screens can be checked.
- **Game Center:** when signed in, the app reports every earned award as an achievement and sends three scores; it sends them again whenever the Awards tab opens, which catches up on games played while signed out. A "Leaderboards and achievements" button opens Game Center. **To do in App Store Connect** (TarGames → Features → Game Center), with these exact ids:
  - Leaderboards (classic, high score is best, integer): `bk.wins` (total wins), `bk.best_score` (best score in a game), `bk.solo_best` (best score beating the Paper Nest).
  - Achievements (one each, 100 points split as you like, not hidden): `bk.` + the award id with `_` for `-`, e.g. `bk.not_a_drop_spilled`, `bk.by_a_whisker`, `bk.empty_combs`, `bk.small_but_mighty`, `bk.only_the_finest`, `bk.wildflower_mix`, `bk.queen_of_the_meadow`, `bk.overflowing`, `bk.night_shift`, `bk.no_second_tries`, `bk.own_path`, `bk.wasp_swatter`, `bk.full_hive_house`, `bk.clean_sweep`, `bk.targames_champion`. Each needs a name, a description, and a 512×512 (or 1024×1024) image.
- Until those exist, Game Center turns the reports down quietly; the awards and stats on the phone work regardless.
- **Set up 2026-12-03:** all three leaderboards (Most Wins, Best Score, Best Win vs. the Wasps) and all 15 achievements exist in App Store Connect with these ids, each with English text and the badge from `design/make-achievement-badge.py` (`design/gamecenter/achievement.png`). Points total 100: 10 each for Not a Drop Spilled, Small but Mighty, Only the Finest, Clean Sweep and TarGames Champion, 5 for the rest; none hidden, each earned once. They are in "Prepare for Submission", which is enough for the sandbox; they go live with the first App Store version (Phase 7). Game Center must stay ticked on the app version in App Store Connect, or Game Center says the app isn't recognized.

## Phase 6 — Polish

- Animations: dice rolling, bees flying to meadows, track steps, the claim, confetti for the winner.
- Sounds, a first-game walkthrough and a rules screen.
- Accessibility: VoiceOver labels, Dynamic Type for the text outside the cards, color-blind-safe Nectar/Pollen (shape and color), Reduce Motion.
- Balance tweaks from real games.

**Started 2026-12-03.** Already there from earlier phases: the 3D dice throw (with a haptic for each knock), a bee flying from its die to the meadow, the wasps' turn stepping through, haptics for a roll, a claim and a win, VoiceOver labels on the table, and Reduce Motion turning the movement off.

**Done so far:**

- **Bees step along the tracks.** Each bee on the table keeps its identity (seat × 100 + bee), so climbing from the flower onto a claim track and each step up it slides the bee across instead of it vanishing and reappearing (`stepping` in `MeadowSlot`, a matched geometry effect).
- **The claim.** A seal in the claiming hive's color stamps down on the table ("Claimed +5", the meadow and who claimed it), honey cells burst out, and it fades after about 2 seconds; with Reduce Motion it only fades in and out. VoiceOver says who claimed what. `ClaimStamp` in `TableEffects.swift`; `GameSession.lastClaim` says which, for moves on this phone, online moves and the wasps' turn alike. Debug builds have **Show the claim seal** in the game menu's Testing section.
- **Confetti** on the end screen for a hive's win (honey cells, petals and paper strips in the winners' colors), not for a wasps' win and not with Reduce Motion (`Confetti`).
- **Sounds**, made by `design/make-sounds.py` (synthesized, so they're our own) into `ios/BeeKingdom/Sounds/`: a knock for each time a die hits the table (louder for harder hits, in time with the haptics), a buzz for a bee flying, a wooden tap for a step up a track, a seal and bell for a claim, a run of bells for a win, and a two-note chime for "your turn" online (it replaces the system sound). They play as ambient audio: silent with the ring switch on silent, and mixed with music. **Sound** in the game menu turns them off (`Sound.swift`).

- **The rules screen** (`RulesScreen` in `ios/BeeKingdom/HowToPlay.swift`): **How to play** under the buttons on the Play screen and in the game menu. One page to scroll: the aim, setting up, your turn (the six dice), bees and meadows, Nectar and Pollen, rerolls and the Honey Press, following, growing (the table of levels), the Paper Nest in short, and playing online. Every number comes from `cards.json` and the engine's `Rules`, so it can't drift from the game. IM Fell has no bold, so the words to find when skimming are in small caps.
- **The first-game walkthrough** (`Walkthrough`, same file): seven pictures to swipe through, made from the game's own pieces (the dice, a real meadow card with its claim track, a bee climbing to a claim, growing from Bud to Cell, following, the reroll and the press), each with a line or two. It's shown once, before the first game on a phone, whichever way that game starts (a new game, Carry on, an invitation or a join code), because `GameFlowView` shows it ahead of the game (`beeKingdom.walkthroughSeen`). **Skip** goes straight to the game; **See it in pictures** on the rules screen shows it again. From there the table's own prompts take over ("Tap a die to see what it can do"). Demo and autoplay launches skip it. Debug: `-show rules` or `-show walkthrough` opens either at launch.
- **Accessibility pass.**
  - Nectar and Pollen by shape as well as color: the stores on your hive and on the nest are now rows of drops (Nectar) and grains (Pollen), filled when held and outlined in the store's color when empty (`ResourcePip`). The dice, cards and score chips already used the two shapes.
  - Dynamic Type, checked on the table at the Accessibility Large size: the dice legend ran off the top of the screen, so at accessibility sizes it lists the six names without their explanations (each die still says what it does when picked); the tray's buttons stack so "Reroll" isn't cut short; the Nectar and Pollen signs on the score chips and the hive's stores grow with the text.
  - Not done: the hives' bees are still told apart by color alone on the table (VoiceOver names them). A letter or pattern per hive would fix that.
- **Balance, by simulation** (`BalanceTests.swift`, full runs only; it prints lines starting `BALANCE`). A steady player that looks one move ahead (points, then bees well up their tracks, then Nectar and Pollen) played 200 games of each kind:
  - Solo: it beat the Sleepy Nest 96% of the time, Busy 91%, Angry 67%, Furious 59%, in 7 to 8 rounds. The four strengths are in the right order and none is a walkover for the wasps, so the original mats' numbers stay as they are.
  - 2 to 4 players: 8 rounds a game, a winning score of 24, hives reaching level 3 on average, and wins spread evenly across the seats (2 players 104/96; 3 players 76/60/64; 4 players 53/51/56/41).

**Still to do:** balance from real games. The simulated player is steady, not clever (it never uses the Honey Press, pays for a reroll or pays to reroll a wasp die), so a person should find the wasps easier than these figures; whether Angry and Furious are hard enough is for the table to say.

## Phase 7 — TestFlight and the App Store

- Apple Developer Program membership ($99 a year), in your name.
- TestFlight builds for the family to try before release.
- App Store listing: name check, screenshots, description, privacy details (Game Center only, no tracking), age rating.
- App Review: the game is our own theme, art and names; only the rules ideas come from the board game you own.

**Started 2026-12-04.**

- **Ready to upload.** The app is version 1.0 (to match the version in App Store Connect); each upload needs the next build number (`CURRENT_PROJECT_VERSION`; 0.1 (1) was the first try; 1.0 (2), 1.0 (4) and 1.0 (5) are uploaded). The build says it uses no encryption beyond Apple's (`ITSAppUsesNonExemptEncryption`), so TestFlight doesn't ask each time, and carries a privacy manifest (`ios/BeeKingdom/PrivacyInfo.xcprivacy`: no tracking; saved settings and file dates as the reasons for the two "required reason" APIs it touches). The icon has no transparency. A release archive builds and signs from the command line; the upload goes through Xcode's Organizer.
- **The listing** is drafted in `ios/appstore/listing.md`: name, subtitle, description, keywords, categories, age rating answers (4+), the privacy answers, review notes and the screenshot order. Eight iPhone screenshots at the 6.9-inch size are in `ios/appstore/screenshots-iphone-6.9/`.
- **Privacy is not "Game Center only".** Sudoku and Trail send the player's name and results to the family leaderboard server, so the listing declares gameplay content and the name (not linked to identity, not tracking), and `privacy.html` at the top of the repo is the privacy policy page Apple requires.

**Still to do:**

- Add the family as TestFlight testers. (1.0 (2) was uploaded 2026-12-04 and 1.0 (4) on 2026-12-05 and 1.0 (5), with watch tokens, on 2026-12-07, all from Xcode's Organizer; the next upload is build 6.)
- Decide iPad or iPhone only (open question 6): iPad needs its own screenshots, and can't be dropped after release.
- Decide what the family leaderboard does in a public app: every copy posts to the one board, and the four-corner admin gesture is open to anyone. Family-only (an unlisted link), a board per family, or no board in the public version.
- Paste the listing into App Store Connect, attach the build, and submit for review.

---

### Open questions to settle along the way

1. Target score to end the game, and whether it changes with player count (take from the original).
2. ~~Follow timer length on phones~~ Settled: online play is turn-based; follows wait 5 hours, turns 24 hours.
3. ~~Game Center or our own server for online play~~ Settled: Game Center turn-based matches.
4. Does everyone in the family have an Apple ID with Game Center, and an iPhone? (Android players couldn't join.)
5. Should the web version of Bee Kingdom stay in the TarGames menu, or come out once the app exists?
6. iPad support, or iPhone only?
