# Bee Kingdom — build plan

Where things stand (2026-12-03): Phase 0 is done. The page, the menu tile, the shared card data and art are in place; the game itself isn't playable yet. Card points, powers and mission bonuses are blank until they're matched by card number from the photos of the original cards.

Each phase ends with something you can open and try. Phases 1–3 run on one phone with no server, so the rules get settled before online play makes bugs harder to find.

---

## Phase 0 — Groundwork (small) ✓ done 2026-12-03

- `bees/index.html` that loads `../shared/core.js` and `../shared/base.css`, plus `bees/bees.css` holding all the garden colors (nothing garden-colored goes into `shared/`).
- Split the code into files, since this game is far bigger than Sudoku or Trail:
  - `bees/cards.js` — data only: 40 meadows, 12 missions, 5 hives + Paper Nest, dice faces, hive levels. Every number the photos will fill in (points, power, track length, mission reward) is a field that can be `null` for now.
  - `bees/art.js` — the SVG flowers, bees, dice faces and hives, moved out of the card gallery so the gallery and the game draw from the same place.
  - `bees/rules.js` — the game engine (Phase 1). No DOM.
  - `bees/ui.js` — drawing screens and taps.
- localStorage prefix `bees-…`; player stays the shared `tg-player`.
- Bee Kingdom tile in the top-level `index.html` menu (the menu otherwise unchanged) and an icon.

**Done when:** the tile opens an empty Bee Kingdom page in the garden look, and the card gallery still renders from the shared `cards.js` / `art.js`.

## Phase 1 — Rules engine (no screens)

A pure state machine: `newGame(players, seed)`, `legalActions(state, who)`, `apply(state, action) → state`. Deterministic, with a seeded dice roller, so the same seed and moves always give the same game. This is what the server will run later too.

- Setup: deal meadows to the table, two missions per player (keep one), starting hive level, Nectar and Pollen.
- A turn: roll as many dice as your hive level allows, then use them one at a time, in any order.
  - Rerolls, paid in Nectar.
  - The Honey Press: two dice in, set a third to any face, once a turn.
  - Each face: fly a bee to a meadow or back to the hive, gain Nectar, gain Pollen, Waggle Dance, Buzz, use a claimed meadow's power.
  - Growing the hive (pay the cost, gain a level: more dice, more bees, points).
- Claim tracks: a bee on a meadow moves along its track with the matching dance; reaching the end claims the meadow (points, power, bee comes home).
- Following: after each die the active player uses, every other player may pay Pollen to copy that action once.
- End: someone reaches the target score → finish the round → missions scored → winner.
- Card powers: a small hook per card (`onUse`, `onClaim`, passive modifiers). Start with the plain ones; the odd ones wait for Phase 6.

**Tests:** a `bees/test.html` page that runs scripted games and checks the totals (no build step, same as the rest of the repo). Include a test that plays thousands of random legal games to catch stuck states.

**Done when:** random games always finish with a winner and no illegal state.

## Phase 2 — Playable on one phone (pass-and-play, for testing)

- Game screen as in the gallery mock-up: room bar, score chips, meadows, dice and comb, Honey Press, your hive mat.
- Tap a die → pick its action → pick the target (meadow, bee). Undo inside the current die.
- Follow sheet with the countdown, shown to the next player.
- "Hand the phone to…" screen between turns so missions stay hidden.
- End screen with scores and missions revealed.

**Done when:** a full 2–4 player game can be played start to finish on one phone. This is the version to play at the table against the real cards and catch rule mistakes.

## Phase 3 — Card numbers and the solo Paper Nest

- Fill points, powers, track lengths and mission rewards in `cards.js` from the photos (batch by card number; the gallery shows which are still blank).
- Write each card's power hook and a test for it.
- Paper Nest (solo wasps): its own die/track behavior from the original's solo rules, its turn played automatically with a short animation.
- Difficulty settings for solo if the original has them.

**Done when:** no blanks left in the gallery, and a solo game against the Paper Nest plays through.

## Phase 4 — Online play, each player on their own phone

The big one. The current Worker only stores leaderboard scores in KV; live games need something that keeps one game in one place and pushes updates to every phone.

- **Server:** a Cloudflare Durable Object per room in the same Worker (`/bees/room/<code>`), with WebSockets. It runs `rules.js` (the same file the phones use), so the server decides what's legal and rolls the dice; phones only send intents.
- **Rooms:** host taps New Game → 4-letter code (and a share link / QR). Others join by code, pick a hive, host starts. 2–5 players.
- **Hidden info:** each phone only receives its own missions.
- **Following across phones:** after each die, other players get the follow sheet with a timer (the server waits for answers or the timeout, then moves on).
- **Reconnect:** a phone that sleeps or drops rejoins the room and gets the full state. Rooms survive a host leaving; finished/abandoned rooms expire after a day.
- **Turn nudges:** "Your turn" toast and sound (shared `core.js` sounds), optional vibration.
- `wrangler.jsonc`: add the Durable Object binding and migration.

**Done when:** three phones on different networks play a full game, including someone closing the app mid-turn and coming back.

## Phase 5 — Awards, stats and leaderboard

- The 15 awards, checked at game end by the engine (no one has to claim them), stored per player like Sudoku and Trail, on an Awards tab.
- Stats tab: games, wins, best score, favorite hive, meadows claimed.
- Leaderboard: add `bees` to `GAMES` in `worker/leaderboard.js` (wins / best score, solo vs Paper Nest as its own board). Same admin gesture as the other games, adapted to this board.
- Menu links on Leaders, Awards and Stats like the other games.

## Phase 6 — Polish

- Animations: dice rolling, bees flying to meadows, track steps, claim burst, confetti for the winner.
- First-game walkthrough (a short guided turn) and a rules page.
- Accessibility pass: tap sizes, color-blind-safe Nectar/Pollen (shape + color), reduced motion.
- Odd card powers left over from Phase 3; balance tweaks from real games.
- README section for Bee Kingdom, update check / service worker like the other games.

---

### Open questions to settle along the way

1. Target score to end the game, and whether it changes with player count (take from the original).
2. Follow timer length on phones (the mock-up shows a countdown; 8–10 s is a guess).
3. Can someone join a game already in progress, or watch it?
4. Should solo games against the Paper Nest go on the leaderboard?
