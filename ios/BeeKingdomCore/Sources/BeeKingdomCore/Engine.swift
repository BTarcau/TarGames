import Foundation

/// Bee Kingdom's rules. Stateless: give it a state and an action, get the next state back.
/// The same seed and the same actions always give the same game.
public struct Engine: Sendable {
    public let cards: CardSet
    public let rules: Rules
    private let meadows: [Int: Meadow]
    private let powers: [Int: Power]

    /// `powers` replaces cards.json's power codes for some meadows (used by tests).
    public init(cards: CardSet, rules: Rules = Rules(), powers: [Int: Power] = [:]) {
        self.cards = cards
        self.rules = rules
        self.meadows = Dictionary(uniqueKeysWithValues: cards.meadows.map { ($0.num, $0) })
        var all: [Int: Power] = [:]
        for m in cards.meadows { all[m.num] = m.parsedPower }
        all.merge(powers) { _, override in override }
        self.powers = all
    }

    public func meadow(_ num: Int) -> Meadow { meadows[num]! }
    public func power(of meadow: Int) -> Power? { powers[meadow] }

    // MARK: - Setup

    /// A new game. `hives` are hive ids from cards.json, one per player, in seat order (1–5 players).
    public func newGame(hives: [String], seed: UInt64) -> GameState {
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

        return GameState(players: players, table: table, deck: deck,
                         phase: .choosingMission(seat: 0), active: 0, dice: [], pressUsed: false,
                         turn: 0, finalRound: false, result: nil, rng: rng)
    }

    // MARK: - Scores

    /// Points on the table right now: hive level plus claimed meadows (missions count only at the end).
    public func score(_ p: PlayerState) -> Int {
        cards.levels[p.level].points + p.claimed.reduce(0) { $0 + meadow($1).value }
    }

    public func missionBonus(_ index: Int) -> Int {
        cards.missions[index].bonus ?? rules.placeholderMissionBonus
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
        case .following(let face, _):
            return [.pass] + effects(for: face, seat: seat, in: s).map { .follow($0) }
        case .playing:
            var out: [Action] = []
            let p = s.players[seat]
            let unused = s.dice.indices.filter { !s.dice[$0].used }
            // One action per distinct face: dice showing the same face do the same thing.
            var seen = Set<Face>()
            for i in unused where seen.insert(s.dice[i].face).inserted {
                out += effects(for: s.dice[i].face, seat: seat, in: s).map { .useDie(i, $0) }
            }
            if p.nectar >= rules.rerollCost {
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
            for r in Resource.allCases where canGrow(p, paying: r) { out.append(.grow(pay: r)) }
            out.append(.endTurn)
            return out
        }
    }

    /// Whether `action` is legal for `seat` now. Faster than searching `legalActions` for rerolls
    /// and the Honey Press, which have many variations.
    public func isLegal(_ action: Action, in s: GameState, for seat: Int) -> Bool {
        guard s.decider == seat else { return false }
        switch (s.phase, action) {
        case (.playing, .reroll(let dice)):
            return s.players[seat].nectar >= rules.rerollCost && !dice.isEmpty
                && Set(dice).count == dice.count && dice.allSatisfy { s.dice.indices.contains($0) && !s.dice[$0].used }
        case (.playing, .press(let spend, let die, let face)):
            let all = spend + [die]
            return !s.pressUsed && spend.count == 2 && Set(all).count == 3
                && all.allSatisfy { s.dice.indices.contains($0) && !s.dice[$0].used }
                && s.dice[die].face != face
        case (.playing, .useDie(let i, let effect)):
            guard s.dice.indices.contains(i), !s.dice[i].used else { return false }
            return effects(for: s.dice[i].face, seat: seat, in: s).contains(effect)
        default:
            return legalActions(in: s, for: seat).contains(action)
        }
    }

    private func canGrow(_ p: PlayerState, paying r: Resource) -> Bool {
        guard p.level + 1 < cards.levels.count, let cost = cards.levels[p.level + 1].cost else { return false }
        return p.resource(r) >= cost
    }

    private func subsets(of items: [Int]) -> [[Int]] {
        (1..<(1 << items.count)).map { mask in items.indices.filter { mask & (1 << $0) != 0 }.map { items[$0] } }
    }

    /// What a die with this face can do for `seat`.
    func effects(for face: Face, seat: Int, in s: GameState) -> [Effect] {
        let p = s.players[seat]
        switch face {
        case .fly:
            var out: [Effect] = []
            for (b, spot) in p.bees.enumerated() {
                for dest in destinations(from: spot, in: s) {
                    out.append(.fly(bee: b, to: dest, power: nil))
                    if case .flower(let m) = dest, let power = powers[m] {
                        out += powerTargets(power, seat: seat, in: s).map { .fly(bee: b, to: dest, power: $0) }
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
            return p.claimed.flatMap { m -> [Effect] in
                guard let power = powers[m] else { return [] }
                return powerTargets(power, seat: seat, in: s).map { .usePower(meadow: m, $0) }
            }
        }
    }

    private func destinations(from spot: Spot, in s: GameState) -> [Destination] {
        var out: [Destination] = []
        if spot != .home { out.append(.home) }
        for m in s.table {
            if spot != .flower(m) { out.append(.flower(m)) }
            if case .track(m, _) = spot {} else { out.append(.track(m)) }
        }
        return out
    }

    private func beesOnTracks(of kind: ClaimTrack?, player p: PlayerState) -> [Int] {
        p.bees.indices.filter { b in
            guard case .track(let m, _) = p.bees[b] else { return false }
            return kind == nil || meadow(m).track == kind
        }
    }

    private func powerTargets(_ power: Power, seat: Int, in s: GameState) -> [PowerTarget] {
        let p = s.players[seat]
        switch power {
        case .gain: return [.nothing]
        case .advance(let kind): return beesOnTracks(of: kind, player: p).map { .bee($0) }
        case .fly:
            return p.bees.indices.flatMap { b in destinations(from: p.bees[b], in: s).map { .fly(bee: b, to: $0) } }
        }
    }

    // MARK: - Applying actions

    /// The state after `seat` takes `action`. Throws if it isn't legal.
    public func apply(_ action: Action, by seat: Int, to state: GameState) throws -> GameState {
        if state.isOver { throw EngineError.gameOver }
        guard state.decider == seat else { throw EngineError.notYourTurn }
        guard isLegal(action, in: state, for: seat) else { throw EngineError.illegal(action) }
        var s = state

        switch action {
        case .keepMission(let i):
            s.players[seat].mission = s.players[seat].missionChoices[i]
            s.players[seat].missionChoices = []
            if seat + 1 < s.players.count {
                s.phase = .choosingMission(seat: seat + 1)
            } else {
                startTurn(of: 0, in: &s)
            }

        case .useDie(let i, let effect):
            let face = s.dice[i].face
            s.dice[i].used = true
            resolve(effect, face: face, seat: seat, in: &s)
            checkTarget(&s)
            beginFollowing(face, in: &s)

        case .reroll(let dice):
            s.players[seat].nectar -= rules.rerollCost
            s.players[seat].stats.rerolls += 1
            for i in dice { s.dice[i].face = roll(&s.rng) }

        case .press(let spend, let die, let face):
            for i in spend { s.dice[i].used = true }
            s.dice[die].face = face
            s.pressUsed = true

        case .grow(let r):
            let cost = cards.levels[s.players[seat].level + 1].cost!
            pay(cost, r, seat: seat, in: &s)
            s.players[seat].level += 1
            s.players[seat].stats.grows += 1
            let more = cards.levels[s.players[seat].level].bees - s.players[seat].bees.count
            if more > 0 { s.players[seat].bees += Array(repeating: .home, count: more) }
            checkTarget(&s)

        case .endTurn:
            endTurn(&s)

        case .follow(let effect):
            guard case .following(let face, var queue) = s.phase else { break }
            s.players[seat].pollen -= rules.followCost
            s.players[seat].stats.follows += 1
            resolve(effect, face: face, seat: seat, in: &s)
            checkTarget(&s)
            queue.removeFirst()
            continueFollowing(face, queue, in: &s)

        case .pass:
            guard case .following(let face, var queue) = s.phase else { break }
            queue.removeFirst()
            continueFollowing(face, queue, in: &s)
        }
        return s
    }

    private func roll(_ rng: inout SeededRandom) -> Face {
        Face.allCases[rng.int(below: Face.allCases.count)]
    }

    private func startTurn(of seat: Int, in s: inout GameState) {
        s.active = seat
        s.turn += 1
        s.players[seat].stats.turns += 1
        s.pressUsed = false
        let n = min(cards.levels[s.players[seat].level].dice, cards.diceTotal)
        s.dice = (0..<n).map { _ in Die(face: roll(&s.rng), used: false) }
        s.phase = .playing
    }

    private func endTurn(_ s: inout GameState) {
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
    private func beginFollowing(_ face: Face, in s: inout GameState) {
        let n = s.players.count
        let queue = (1..<n).map { (s.active + $0) % n }
        continueFollowing(face, queue, in: &s)
    }

    /// Leave out anyone who can't pay or has nothing the die would do (checked again after each
    /// follow, since a claim can send bees home); back to the active player when no one is left.
    private func continueFollowing(_ face: Face, _ queue: [Int], in s: inout GameState) {
        let state = s
        let queue = queue.filter {
            state.players[$0].pollen >= rules.followCost && !effects(for: face, seat: $0, in: state).isEmpty
        }
        s.phase = queue.isEmpty ? .playing : .following(face: face, queue: queue)
    }

    private func checkTarget(_ s: inout GameState) {
        if s.players.contains(where: { score($0) >= cards.target }) { s.finalRound = true }
    }

    private func gain(_ n: Int, _ r: Resource, seat: Int, in s: inout GameState) {
        switch r {
        case .nectar: s.players[seat].nectar = min(cards.maxResource, s.players[seat].nectar + n)
        case .pollen: s.players[seat].pollen = min(cards.maxResource, s.players[seat].pollen + n)
        }
    }

    private func pay(_ n: Int, _ r: Resource, seat: Int, in s: inout GameState) {
        switch r {
        case .nectar: s.players[seat].nectar -= n
        case .pollen: s.players[seat].pollen -= n
        }
    }

    private func resolve(_ effect: Effect, face: Face, seat: Int, in s: inout GameState) {
        switch effect {
        case .fly(let bee, let dest, let power):
            fly(bee, to: dest, seat: seat, in: &s)
            if case .flower(let m) = dest, let power, let p = powers[m] {
                use(p, target: power, seat: seat, in: &s)
            }
        case .gather:
            let r: Resource = face == .nectar ? .nectar : .pollen
            let p = s.players[seat]
            var n = p.bees.filter { if case .flower(let m) = $0 { meadow(m).res == r } else { false } }.count
            if r == .nectar { n += p.bees.filter { $0 == .home }.count }
            gain(n, r, seat: seat, in: &s)
        case .advance(let bee):
            advance(bee, seat: seat, in: &s)
        case .usePower(let m, let target):
            if let p = powers[m] { use(p, target: target, seat: seat, in: &s) }
        }
    }

    private func fly(_ bee: Int, to dest: Destination, seat: Int, in s: inout GameState) {
        switch dest {
        case .home: s.players[seat].bees[bee] = .home
        case .flower(let m): s.players[seat].bees[bee] = .flower(m)
        case .track(let m): s.players[seat].bees[bee] = .track(m, step: 0)
        }
    }

    private func use(_ power: Power, target: PowerTarget, seat: Int, in s: inout GameState) {
        switch (power, target) {
        case (.gain(let r, let n), _): gain(n, r, seat: seat, in: &s)
        case (.advance, .bee(let b)): advance(b, seat: seat, in: &s)
        case (.fly, .fly(let b, let dest)): fly(b, to: dest, seat: seat, in: &s)
        default: break
        }
    }

    /// One step up the claim track; reaching the top claims the meadow.
    private func advance(_ bee: Int, seat: Int, in s: inout GameState) {
        guard case .track(let m, let step) = s.players[seat].bees[bee] else { return }
        if step + 1 >= meadow(m).length {
            claim(m, seat: seat, in: &s)
        } else {
            s.players[seat].bees[bee] = .track(m, step: step + 1)
        }
    }

    /// The meadow goes to `seat`, every bee there (anyone's) flies home, and a new meadow is dealt.
    private func claim(_ m: Int, seat: Int, in s: inout GameState) {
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

    private func finish(_ s: inout GameState) {
        let met = s.players.map { p in p.mission.map { missionMet($0, by: p.seat, in: s) } ?? false }
        let scores = s.players.map { p in score(p) + (met[p.seat] ? missionBonus(p.mission!) : 0) }
        let top = scores.max() ?? 0
        var winners = s.players.indices.filter { scores[$0] == top }
        var tiebreak = false
        if winners.count > 1 {
            // Tiebreaker: most meadows claimed, then most Nectar and Pollen left.
            tiebreak = true
            let players = s.players
            let key = { (i: Int) in (players[i].claimed.count, players[i].nectar + players[i].pollen) }
            let best = winners.map(key).max { $0 < $1 }!
            winners = winners.filter { key($0) == best }
        }
        s.result = GameResult(scores: scores, missionsMet: met, winners: winners, wonOnTiebreak: tiebreak && winners.count == 1)
        s.phase = .over
        s.dice = []
    }

    /// Whether the player at `seat` meets mission number `index`.
    public func missionMet(_ index: Int, by seat: Int, in s: GameState) -> Bool {
        let mission = cards.missions[index]
        let p = s.players[seat]
        /// At least one, and no one else has more.
        func most(_ count: (PlayerState) -> Int) -> Bool {
            let mine = count(p)
            return mine > 0 && s.players.allSatisfy { count($0) <= mine }
        }
        switch mission.name {
        case "Nectar Hoarder": return most { $0.claimed.filter { meadow($0).res == .nectar }.count }
        case "Pollen Packer": return most { $0.claimed.filter { meadow($0).res == .pollen }.count }
        case "Royal Jelly": return most { $0.level }
        case "Big Bouquet": return most { $0.claimed.count }
        case "Dance Captain": return most { $0.claimed.filter { meadow($0).track == .waggleDance }.count }
        case "Loudest Buzz": return most { $0.claimed.filter { meadow($0).track == .buzz }.count }
        case "Full Combs": return p.nectar >= 5 && p.pollen >= 5
        case "Busy Bees": return !p.bees.contains(.home)
        default:
            if let (need, names) = Engine.claimList(mission.goal) {
                return p.claimed.filter { names.contains(meadow($0).name) }.count >= need
            }
            return false
        }
    }

    /// Reads goals written as "Claim 2 of: A, B, C." into (2, [A, B, C]).
    static func claimList(_ goal: String) -> (Int, Set<String>)? {
        guard goal.hasPrefix("Claim "), let colon = goal.firstIndex(of: ":") else { return nil }
        let head = goal[goal.index(goal.startIndex, offsetBy: 6)..<colon]   // "2 of"
        guard let need = Int(head.split(separator: " ").first ?? "") else { return nil }
        var list = goal[goal.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        if list.hasSuffix(".") { list.removeLast() }
        return (need, Set(list.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }))
    }
}
