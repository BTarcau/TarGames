import Foundation

/// Bee Kingdom's rules. Stateless: give it a state and an action, get the next state back.
/// The same seed and the same actions always give the same game.
public struct Engine: Sendable {
    public let cards: CardSet
    public let rules: Rules
    private let meadows: [Int: Meadow]
    private let points: [Int: Int]
    private let lengths: [Int: Int]
    private let powers: [Int: Power]

    /// `powers` replaces some meadows' powers from `MeadowPowers.table` (for tests).
    /// The card set must have every meadow's points and track length filled in.
    public init(cards: CardSet, rules: Rules = Rules(), powers: [Int: Power] = [:]) {
        let blank = cards.meadows.filter { $0.points == nil || $0.trackLen == nil }.map(\.name)
        precondition(blank.isEmpty, "cards.json has meadows without points or track length: \(blank)")
        self.cards = cards
        self.rules = rules
        self.meadows = Dictionary(uniqueKeysWithValues: cards.meadows.map { ($0.num, $0) })
        self.points = Dictionary(uniqueKeysWithValues: cards.meadows.map { ($0.num, $0.points!) })
        self.lengths = Dictionary(uniqueKeysWithValues: cards.meadows.map { ($0.num, $0.trackLen!) })
        self.powers = MeadowPowers.table.merging(powers) { _, override in override }
    }

    public func meadow(_ num: Int) -> Meadow { meadows[num]! }
    public func power(of meadow: Int) -> Power? { powers[meadow] }
    /// A meadow's points.
    public func value(_ meadow: Int) -> Int { points[meadow]! }
    /// Steps on a meadow's claim track.
    public func length(_ meadow: Int) -> Int { lengths[meadow]! }

    // MARK: - Setup

    /// A new game. `hives` are hive ids from cards.json, one per player, in seat order (1–5 players).
    /// `watches`: follow with watch tokens instead of being asked after each die (see Watch.swift).
    public func newGame(hives: [String], seed: UInt64, watches: Bool = false) -> GameState {
        precondition((1...cards.hives.count).contains(hives.count), "1 to \(cards.hives.count) players")
        var rng = SeededRandom(seed: seed)
        var deck = cards.meadows.map(\.num)
        rng.shuffle(&deck)
        var missionDeck = Array(cards.missions.indices)
        rng.shuffle(&missionDeck)

        var players: [PlayerState] = []
        for (seat, hive) in hives.enumerated() {
            let dealt = Array(missionDeck.prefix(rules.missionsDealt))
            missionDeck.removeFirst(dealt.count)
            players.append(PlayerState(
                seat: seat, hive: hive, level: 0,
                nectar: min(cards.start.nectar, cards.maxResource),
                pollen: min(cards.start.pollen, cards.maxResource),
                bees: Array(repeating: .home, count: cards.levels[0].bees),
                claimed: [], missionChoices: dealt, mission: nil, stats: PlayerStats()))
        }

        var table: [Int] = []
        for _ in 0..<min(hives.count + rules.extraMeadows, deck.count) { table.append(deck.removeLast()) }

        var s = GameState(players: players, table: table, deck: deck,
                          phase: .choosingMission(seat: 0), active: 0, dice: [], pressUsed: false,
                          turn: 0, finalRound: false, firstToTarget: nil, followedBy: [], onceUsed: [],
                          result: nil, rng: rng)
        if watches {
            s.watches = Array(repeating: [], count: players.count)
            s.watchFires = []
        }
        return s
    }

    // MARK: - Scores

    /// Points on the table right now: hive level plus claimed meadows (the secret mission isn't in it).
    public func score(_ p: PlayerState) -> Int {
        let level = p.nestStrength.map { nestLevel($0, p.level).points } ?? cards.levels[p.level].points
        return level + p.claimed.reduce(0) { $0 + value($1) }
    }

    /// Points that count toward the target: the table score plus the kept mission's bonus if it
    /// is met right now. 18 on the table and a met 3-point mission reaches 21.
    public func targetScore(_ seat: Int, in s: GameState) -> Int {
        score(s.players[seat]) + missionPoints(for: seat, in: s)
    }

    // MARK: - Legal actions

    /// Every action `seat` may take now. Empty when it isn't their decision.
    public func legalActions(in s: GameState, for seat: Int) -> [Action] {
        guard s.decider == seat else { return [] }
        switch s.phase {
        case .over:
            return []
        case .choosingMission:
            return s.players[seat].missionChoices.indices.map { .keepMission($0) }
        case .waspDie:
            return [.letWaspGo] + (canPayWaspReroll(s) ? [.rerollWasp] : [])
        case .following(let face, _, let cost):
            return [.pass] + followEffects(face, seat: seat, cost: cost, in: s).map { .follow($0) }
        case .playing:
            var out: [Action] = []
            let p = s.players[seat]
            let unused = s.dice.indices.filter { !s.dice[$0].used }
            // One action per distinct face: dice showing the same face do the same thing.
            var seen = Set<Face>()
            for i in unused where seen.insert(s.dice[i].face).inserted {
                let ctx = PowerContext(seat: seat, die: i, depth: 0)
                out += usefulEffects(for: s.dice[i].face, ctx: ctx, in: s).map { .useDie(i, $0) }
            }
            if p.nectar >= rerollPrice(s) {
                out += subsets(of: unused).map { .reroll($0) }
            }
            if !s.pressUsed && unused.count >= 3 {
                for a in 0..<unused.count {
                    for b in (a + 1)..<unused.count {
                        for t in unused where t != unused[a] && t != unused[b] {
                            for f in Face.allCases where f != s.dice[t].face {
                                out.append(.press(spend: [unused[a], unused[b]], die: t, face: f))
                            }
                        }
                    }
                }
            }
            out += watchActions(for: seat, in: s)
            out.append(.endTurn)
            return out
        }
    }

    /// Whether `action` is legal for `seat` now. Faster than searching `legalActions` for rerolls
    /// and the Honey Press, which have many variations.
    public func isLegal(_ action: Action, in s: GameState, for seat: Int) -> Bool {
        // Watches change at any time, from any hive (see Watch.swift).
        if case .watches(let list) = action { return canSetWatches(list, by: seat, in: s) }
        guard s.decider == seat else { return false }
        switch (s.phase, action) {
        case (.playing, .reroll(let dice)):
            return s.players[seat].nectar >= rerollPrice(s) && !dice.isEmpty
                && Set(dice).count == dice.count && dice.allSatisfy { s.dice.indices.contains($0) && !s.dice[$0].used }
        case (.playing, .press(let spend, let die, let face)):
            let all = spend + [die]
            return !s.pressUsed && spend.count == 2 && Set(all).count == 3
                && all.allSatisfy { s.dice.indices.contains($0) && !s.dice[$0].used }
                && s.dice[die].face != face
        case (.playing, .useDie(let i, let effect)):
            guard s.dice.indices.contains(i), !s.dice[i].used else { return false }
            return usefulEffects(for: s.dice[i].face, ctx: PowerContext(seat: seat, die: i, depth: 0), in: s).contains(effect)
        case (.following(let face, _, let cost), .follow(let effect)):
            return followEffects(face, seat: seat, cost: cost, in: s).contains(effect)
        default:
            return legalActions(in: s, for: seat).contains(action)
        }
    }

    /// What growing `seat`'s hive one level costs now, or nil at the top level.
    /// Borage Bed takes 1 off while no hive is smaller than theirs.
    public func growCost(_ seat: Int, _ s: GameState) -> Int? {
        let p = s.players[seat]
        guard p.level + 1 < cards.levels.count, let cost = cards.levels[p.level + 1].cost else { return nil }
        let smallest = s.players.allSatisfy { $0.isNest || $0.level >= p.level }
        let discount = smallest && p.claimed.contains { powers[$0] == .smallHiveDiscount } ? 1 : 0
        return max(0, cost - discount)
    }

    private func canGrow(_ seat: Int, paying r: Resource, _ s: GameState) -> Bool {
        guard let cost = growCost(seat, s) else { return false }
        return s.players[seat].resource(r) >= cost
    }

    func subsets(of items: [Int]) -> [[Int]] {
        guard !items.isEmpty else { return [] }
        return (1..<(1 << items.count)).map { mask in items.indices.filter { mask & (1 << $0) != 0 }.map { items[$0] } }
    }

    /// What a die with this face can do for `seat`.
    func effects(for face: Face, seat: Int, in s: GameState) -> [Effect] {
        effects(for: face, ctx: PowerContext(seat: seat, die: nil, depth: 0), in: s)
    }

    func effects(for face: Face, ctx: PowerContext, in s: GameState) -> [Effect] {
        let p = s.players[ctx.seat]
        switch face {
        case .fly:
            var out: [Effect] = []
            for b in beesHomeFirst(p) {
                for dest in destinations(for: b, of: p, in: s) {
                    out.append(.fly(bee: b, to: dest, power: nil))
                    if case .flower(let m) = dest, usable(m, ctx, s) != nil {
                        // The power's choices are worked out with the bee already landed.
                        var landed = s
                        landed.players[ctx.seat].bees[b] = .flower(m)
                        out += targets(m, ctx, landed).map { .fly(bee: b, to: dest, power: $0) }
                    }
                }
            }
            return out
        case .nectar, .pollen:
            return [.gather]
        case .dance, .buzz:
            let kind: ClaimTrack = face == .dance ? .waggleDance : .buzz
            return beesOnTracks(of: kind, player: p).map { .advance(bee: $0) }
        case .garden:
            // Grow the hive, or use the power of a meadow you've claimed.
            let grows = Resource.allCases.filter { canGrow(ctx.seat, paying: $0, s) }.map { Effect.grow(pay: $0) }
            return grows + p.claimed.flatMap { m in targets(m, ctx, s).map { .usePower(meadow: m, $0) } }
        }
    }

    /// Where bee `b` can fly. A hive has at most one bee on each claim track and one on each
    /// flower (other hives' bees can share them), so a track or flower another of its bees is
    /// already on isn't one of them.
    func destinations(for b: Int, of p: PlayerState, in s: GameState) -> [Destination] {
        destinations(from: p.bees[b], in: s).filter { dest in
            switch dest {
            case .track(let m): !p.bees.indices.contains { $0 != b && p.bees[$0].isOnTrack(of: m) }
            case .flower(let m): !p.bees.indices.contains { $0 != b && p.bees[$0] == .flower(m) }
            case .home: true
            }
        }
    }

    /// Every place a bee at `spot` could fly, before the one-bee-per-track rule. A flying bee
    /// must change meadows (as in the rulebook): it can't go from a meadow's flower to that
    /// meadow's claim track, or back down. Flying home is always allowed.
    func destinations(from spot: Spot, in s: GameState) -> [Destination] {
        var out: [Destination] = []
        if spot != .home { out.append(.home) }
        for m in s.table where spot.meadow != m {
            out.append(.flower(m))
            out.append(.track(m))
        }
        return out
    }

    /// A hive's bees in the order their moves are offered: those at home first, then those on a
    /// flower, then those on a track.
    func beesHomeFirst(_ p: PlayerState) -> [Int] {
        func rank(_ spot: Spot) -> Int {
            switch spot {
            case .home: 0
            case .flower: 1
            case .track: 2
            }
        }
        return p.bees.indices.sorted { (rank(p.bees[$0]), $0) < (rank(p.bees[$1]), $1) }
    }

    func beesOnTracks(of kind: ClaimTrack?, player p: PlayerState) -> [Int] {
        p.bees.indices.filter { b in
            guard case .track(let m, _) = p.bees[b] else { return false }
            return kind == nil || meadow(m).track == kind
        }
    }

    // MARK: - Applying actions

    /// The state after `seat` takes `action`. Throws if it isn't legal.
    /// `knownLegal`: the action came from `legalActions` for this very state, so it isn't checked
    /// again. Checking a die's move means working out every move of that die, so previewing each
    /// of a Fly's thousand moves in turn (to say what it brings) took seconds with the check.
    /// `beforeFollows`: for a die, stop once its own move is made, before working out who may
    /// follow it (or whose watch goes off). That means listing every follow open to every other
    /// hive, so with it a preview of each of a Fly's moves took seconds at a full table.
    public func apply(_ action: Action, by seat: Int, to state: GameState, knownLegal: Bool = false,
                      beforeFollows: Bool = false) throws -> GameState {
        if state.isOver { throw EngineError.gameOver }
        guard state.decider == seat || action.isWatch else { throw EngineError.notYourTurn }
        guard knownLegal || isLegal(action, in: state, for: seat) else { throw EngineError.illegal(action) }
        var s = state

        switch action {
        case .keepMission(let i):
            s.players[seat].mission = s.players[seat].missionChoices[i]
            s.players[seat].missionChoices = []
            if let next = s.players.indices.first(where: { $0 > seat && !s.players[$0].isNest }) {
                s.phase = .choosingMission(seat: next)
            } else {
                startTurn(of: 0, in: &s)
            }

        case .useDie(let i, let effect):
            let face = s.dice[i].face
            s.dice[i].used = true
            let anyAction = resolve(effect, face: face, ctx: PowerContext(seat: seat, die: i, depth: 0), in: &s)
            checkTarget(&s, actor: seat)
            // Orange Grove: the others follow the action it took, for free.
            if beforeFollows {
                break
            } else if s.usesWatches {
                fireWatches(anyAction ?? face, free: anyAction != nil, in: &s)
            } else if s.followsAfterTurn {
                // Online, following after the turn: the others decide then, all of its dice at once.
                s.online!.offers.append(FollowOffer(face: anyAction ?? face, cost: followCost(free: anyAction != nil, s)))
            } else {
                beginFollowing(anyAction ?? face, free: anyAction != nil, in: &s)
            }

        case .reroll(let dice):
            s.players[seat].nectar -= rerollPrice(s)
            s.freeRerollUsed = true
            s.players[seat].stats.rerolls += 1
            for i in dice { s.dice[i].face = roll(&s.rng) }

        case .press(let spend, let die, let face):
            for i in spend { s.dice[i].used = true; s.dice[i].spent = true }
            s.dice[die].face = face
            s.pressUsed = true

        case .grow(let r):
            pay(growCost(seat, s)!, r, seat: seat, in: &s)
            grow(seat, in: &s)
            checkTarget(&s, actor: seat)

        case .endTurn:
            if s.followsAfterTurn { beginOnlineFollows(&s) } else { endTurn(&s) }

        case .follow(let effect):
            guard case .following(let face, var queue, let cost) = s.phase else { break }
            s = followed(effect, by: seat, in: s)
            if s.followsAfterTurn { nextOnlineFollow(&s); break }
            queue.removeFirst()
            continueFollowing(face, queue, cost: cost, in: &s)

        case .pass:
            guard case .following(let face, var queue, let cost) = s.phase else { break }
            if s.followsAfterTurn { nextOnlineFollow(&s); break }
            queue.removeFirst()
            continueFollowing(face, queue, cost: cost, in: &s)

        case .rerollWasp:
            rerollWasp(&s)

        case .letWaspGo:
            letWaspGo(&s)

        case .watches(let list):
            s.watches![seat] = WatchStack(list)
        }
        return s
    }

    /// The state right after `seat` follows with `effect`, before anyone else decides (and, in a
    /// solo game, before the nest's turn carries on). The app shows the wasps' turn from here.
    public func followed(_ effect: Effect, by seat: Int, in state: GameState) -> GameState {
        guard case .following(let face, _, let cost) = state.phase else { return state }
        var s = state
        s.players[seat].pollen -= cost
        s.players[seat].stats.follows += 1
        if !s.followedBy.contains(seat) { s.followedBy.append(seat) }
        resolve(effect, face: face, ctx: PowerContext(seat: seat, die: nil, depth: 0), in: &s)
        checkTarget(&s, actor: seat)
        return s
    }

    func roll(_ rng: inout SeededRandom) -> Face {
        Face.allCases[rng.int(below: Face.allCases.count)]
    }

    /// What the active player's next reroll costs: the first each turn is free, then Nectar.
    public func rerollPrice(_ s: GameState) -> Int {
        s.freeRerollUsed == true ? rules.rerollCost : 0
    }

    func startTurn(of seat: Int, in s: inout GameState) {
        s.active = seat
        s.turn += 1
        s.players[seat].stats.turns += 1
        s.pressUsed = false
        s.freeRerollUsed = nil
        s.followedBy = []
        s.onceUsed = []
        if s.usesWatches { s.watchFires = [] }
        if s.players[seat].isNest {
            // The wasps roll one die at a time as their turn plays out.
            s.dice = []
            s.solo?.log = []
            s.phase = .playing
            runNest(&s)
            return
        }
        let n = min(cards.levels[s.players[seat].level].dice, cards.diceTotal)
        s.dice = (0..<n).map { _ in Die(face: roll(&s.rng)) }
        s.phase = .playing
    }

    func endTurn(_ s: inout GameState) {
        // Bees flying home (or staying out) can meet a mission at the end of a turn.
        checkTarget(&s, actor: s.active)
        if s.isOver { return }
        let next = (s.active + 1) % s.players.count
        // Out of meadows: nothing left to claim, so this round is the last.
        if s.table.isEmpty && s.deck.isEmpty { s.finalRound = true }
        if s.finalRound && next == 0 {
            finish(&s)
        } else {
            startTurn(of: next, in: &s)
        }
    }

    /// After the active player uses a die, the others may follow it, in seat order after them.
    /// Following costs Pollen (2 if the active player has Sunflower Field), or nothing after Orange Grove.
    private func beginFollowing(_ face: Face, free: Bool, in s: inout GameState) {
        let n = s.players.count
        // The Paper Nest never follows.
        let queue = (1..<n).map { (s.active + $0) % n }.filter { !s.players[$0].isNest }
        continueFollowing(face, queue, cost: followCost(free: free, s), in: &s)
    }

    /// What following the active player's die costs: 2 Pollen against Sunflower Field, nothing after Orange Grove.
    func followCost(free: Bool, _ s: GameState) -> Int {
        let dear = s.players[s.active].claimed.contains { powers[$0] == .dearFollows }
        return free ? 0 : rules.followCost + (dear ? 1 : 0)
    }

    /// Leave out anyone who can't pay or has nothing the die would do (checked again after each
    /// follow, since a claim can send bees home); back to the active player when no one is left.
    func continueFollowing(_ face: Face, _ queue: [Int], cost: Int, in s: inout GameState) {
        if s.isOver { return }
        let state = s
        let queue = queue.filter {
            state.players[$0].pollen >= cost && !followEffects(face, seat: $0, cost: cost, in: state).isEmpty
        }
        if queue.isEmpty && s.players[s.active].isNest {
            // You followed (or passed on) a wasp die: the nest's turn carries on.
            s.phase = .playing
            runNest(&s)
            return
        }
        s.phase = queue.isEmpty ? .playing : .following(face: face, queue: queue, cost: cost)
    }

    /// What following a die can do, worked out after paying to follow (so a power that costs
    /// Pollen is only offered if there's enough left).
    func followEffects(_ face: Face, seat: Int, cost: Int, in s: GameState) -> [Effect] {
        var paid = s
        paid.players[seat].pollen -= cost
        let ctx = PowerContext(seat: seat, die: nil, depth: 0)
        // Paying to follow and getting back only what was paid (1 Pollen for 1 Pollen) is no move,
        // and neither is paying for something that does nothing (Dust Pollen with no bee at a
        // Pollen meadow): a hive with only such follows isn't asked at all.
        return effects(for: face, ctx: ctx, in: paid).filter {
            changes($0, face: face, ctx: ctx, from: paid, comparedTo: paid)
                && changes($0, face: face, ctx: ctx, from: paid, comparedTo: s)
        }
    }

    /// What a die can do for its owner on their turn, leaving out moves that change nothing
    /// (gathering with nowhere to gather from, a power with nothing to act on).
    func usefulEffects(for face: Face, ctx: PowerContext, in s: GameState) -> [Effect] {
        effects(for: face, ctx: ctx, in: s).filter { changes($0, face: face, ctx: ctx, from: s, comparedTo: s) }
    }

    /// Whether doing `effect` from `start` leaves the game any different from `before`: anything
    /// at all on the table, in a hive or in the deck. Who followed, the tallies, and a once-a-turn
    /// power marked used don't count, so using one up for nothing is no move either.
    func changes(_ effect: Effect, face: Face, ctx: PowerContext, from start: GameState, comparedTo before: GameState) -> Bool {
        var after = start
        // A power that hands over another action is a move in itself.
        if resolve(effect, face: face, ctx: ctx, in: &after) != nil { return true }
        // Anything left to chance (a reroll, a card drawn) is a move, whatever it happens to give.
        if after.rng != start.rng { return true }
        for i in after.players.indices where before.players.indices.contains(i) {
            after.players[i].stats = before.players[i].stats
        }
        after.followedBy = before.followedBy
        after.watchFires = before.watchFires
        after.onceUsed = before.onceUsed
        after.rng = before.rng
        return after != before
    }

    /// Notes who reached the target first (the player acting, then seat order, if several at once).
    func checkTarget(_ s: inout GameState, actor: Int) {
        if s.isOver { return }
        if s.solo != nil { checkSoloTarget(&s, actor: actor); return }
        let reached = s.players.indices.filter { targetScore($0, in: s) >= cards.target }
        guard !reached.isEmpty else { return }
        s.finalRound = true
        if s.firstToTarget == nil { s.firstToTarget = reached.contains(actor) ? actor : reached[0] }
    }

    func gain(_ n: Int, _ r: Resource, seat: Int, in s: inout GameState) {
        let cap = maxResource(of: s.players[seat])
        switch r {
        case .nectar: s.players[seat].nectar = min(cap, s.players[seat].nectar + n)
        case .pollen: s.players[seat].pollen = min(cap, s.players[seat].pollen + n)
        }
    }

    /// The most Nectar (or Pollen) a hive can hold: the nest's store is smaller.
    public func maxResource(of p: PlayerState) -> Int {
        if let n = p.nestStrength { return cards.paperNest.strengths[n].store }
        return cards.maxResource
    }

    func pay(_ n: Int, _ r: Resource, seat: Int, in s: inout GameState) {
        switch r {
        case .nectar: s.players[seat].nectar -= n
        case .pollen: s.players[seat].pollen -= n
        }
    }

    /// One level up: bees join at once, the extra die comes with the next turn's roll.
    func grow(_ seat: Int, in s: inout GameState) {
        s.players[seat].level += 1
        s.players[seat].stats.grows += 1
        let more = cards.levels[s.players[seat].level].bees - s.players[seat].bees.count
        if more > 0 { s.players[seat].bees += Array(repeating: .home, count: more) }
    }

    /// Carries out an effect. Returns the face Orange Grove chose, if it was used.
    @discardableResult
    func resolve(_ effect: Effect, face: Face, ctx: PowerContext, in s: inout GameState) -> Face? {
        let seat = ctx.seat
        switch effect {
        case .fly(let bee, let dest, let target):
            fly(bee, to: dest, seat: seat, in: &s)
            if case .flower(let m) = dest, let target { return use(m, target, ctx, &s) }
        case .gather:
            let r: Resource = face == .nectar ? .nectar : .pollen
            let p = s.players[seat]
            // As in the rulebook: a bee at a meadow gathers there, on its flower or on its claim track.
            var n = p.bees.filter { $0.meadow.map { meadow($0).res == r } ?? false }.count
            if r == .nectar { n += p.bees.filter { $0 == .home }.count }
            gain(n, r, seat: seat, in: &s)
        case .advance(let bee):
            advance(bee, steps: 1, seat: seat, in: &s)
        case .usePower(let m, let target):
            return use(m, target, ctx, &s)
        case .grow(let r):
            pay(growCost(seat, s)!, r, seat: seat, in: &s)
            grow(seat, in: &s)
        }
        return nil
    }

    func fly(_ bee: Int, to dest: Destination, seat: Int, in s: inout GameState) {
        switch dest {
        case .home: s.players[seat].bees[bee] = .home
        case .flower(let m): s.players[seat].bees[bee] = .flower(m)
        case .track(let m): s.players[seat].bees[bee] = .track(m, step: 0)
        }
    }

    /// `steps` up the claim track; reaching the top claims the meadow.
    func advance(_ bee: Int, steps: Int, seat: Int, in s: inout GameState) {
        guard case .track(let m, let step) = s.players[seat].bees[bee] else { return }
        if step + steps >= length(m) {
            claim(m, seat: seat, in: &s)
        } else {
            s.players[seat].bees[bee] = .track(m, step: step + steps)
        }
    }

    /// The meadow goes to `seat`, every bee there (anyone's) flies home, and a new meadow is dealt.
    func claim(_ m: Int, seat: Int, in s: inout GameState) {
        s.players[seat].claimed.append(m)
        for p in s.players.indices {
            for b in s.players[p].bees.indices where s.players[p].bees[b].meadow == m {
                s.players[p].bees[b] = .home
            }
        }
        if let i = s.table.firstIndex(of: m) {
            if let next = s.deck.popLast() { s.table[i] = next } else { s.table.remove(at: i) }
        }
    }

    // MARK: - End of game

    /// Ends the game. `solo` says how a solo game ended: when someone reached the target or the
    /// nest reached the top, that decides the winner, not the scores.
    func finish(_ s: inout GameState, solo: SoloEnd? = nil) {
        let bonus = s.players.map { missionPoints(for: $0.seat, in: s) }
        let scores = s.players.map { score($0) + bonus[$0.seat] }
        let top = scores.max() ?? 0
        var winners = s.players.indices.filter { scores[$0] == top }
        var tiebreak = false
        if winners.count > 1 {
            // Tiebreaker, as in the rulebook: most meadows claimed, then the highest hive level,
            // then most Nectar and Pollen left.
            tiebreak = true
            let players = s.players
            let key = { (i: Int) in (players[i].claimed.count, players[i].level, players[i].nectar + players[i].pollen) }
            let best = winners.map(key).max { $0 < $1 }!
            winners = winners.filter { key($0) == best }
        }
        var soloEnd = solo
        if let solo = s.solo {
            switch soloEnd {
            case .nestTopped, .nestReachedTarget: winners = [solo.nest]; tiebreak = false
            case .youReachedTarget: winners = [solo.player]; tiebreak = false
            case .outOfMeadows, nil: soloEnd = .outOfMeadows
            }
        }
        s.result = GameResult(scores: scores, missionsMet: bonus.map { $0 > 0 }, missionPoints: bonus,
                              winners: winners, wonOnTiebreak: tiebreak && winners.count == 1, solo: soloEnd)
        s.phase = .over
        s.dice = []
    }

    /// Points the player at `seat` gets from their kept mission now (0 if not met).
    public func missionPoints(for seat: Int, in s: GameState) -> Int {
        guard let index = s.players[seat].mission else { return 0 }
        let mission = cards.missions[index]
        guard let result = missionResult(index, by: seat, in: s) else { return 0 }
        let full = mission.bonus ?? 0
        // Tied for the most (or fewest): the card's tie bonus with 3+ players; the full bonus with 2.
        if result == .tied && s.players.count >= 3 { return mission.tieBonus ?? full }
        return full
    }

    public enum MissionResult: Sendable { case met, tied }

    /// Whether the player at `seat` meets mission number `index`: nil if not, `.tied` when they
    /// share the most (or fewest) with someone else.
    public func missionResult(_ index: Int, by seat: Int, in s: GameState) -> MissionResult? {
        let p = s.players[seat]
        func check(_ ok: Bool) -> MissionResult? { ok ? .met : nil }
        /// At least one, and no one has more. Tied if someone else has as many.
        func most(_ count: (PlayerState) -> Int) -> MissionResult? {
            let mine = count(p)
            guard mine > 0, s.players.allSatisfy({ count($0) <= mine }) else { return nil }
            return s.players.contains { $0.seat != seat && count($0) == mine } ? .tied : .met
        }
        func fewest(_ count: (PlayerState) -> Int) -> MissionResult? {
            let mine = count(p)
            guard s.players.allSatisfy({ count($0) >= mine }) else { return nil }
            return s.players.contains { $0.seat != seat && count($0) == mine } ? .tied : .met
        }
        let dance = p.claimed.filter { meadow($0).track == .waggleDance }.count
        let buzz = p.claimed.count - dance

        switch cards.missions[index].name {
        case "Big Bouquet": return most { $0.claimed.count }
        case "Royal Jelly": return check(p.level == cards.levels.count - 1)
        case "Nectar Hoarder": return most(\.nectar)
        case "Pollen Packer": return most(\.pollen)
        case "First Light": return check(s.firstToTarget == seat)
        case "Home by Dusk": return check(p.bees.allSatisfy { $0 == .home })
        case "Loudest Buzz": return most { $0.claimed.filter { meadow($0).track == .buzz }.count }
        case "Dance Captain": return most { $0.claimed.filter { meadow($0).track == .waggleDance }.count }
        case "Quiet Corner": return fewest { $0.claimed.count }
        case "Busy Bees": return check(!p.bees.contains(.home))
        case "Perfect Balance": return check(dance > 0 && dance == buzz)
        case "Full Combs": return check(p.nectar >= 3 && p.pollen >= 3)
        default: return nil
        }
    }

    /// The mission names the engine knows how to check.
    public static let missionNames: Set<String> = [
        "Big Bouquet", "Royal Jelly", "Nectar Hoarder", "Pollen Packer", "First Light", "Home by Dusk",
        "Loudest Buzz", "Dance Captain", "Quiet Corner", "Busy Bees", "Perfect Balance", "Full Combs",
    ]
}
