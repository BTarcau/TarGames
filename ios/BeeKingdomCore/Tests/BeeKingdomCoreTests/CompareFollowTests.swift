import Foundation
import Testing
@testable import BeeKingdomCore

// Following at the table vs watch tokens: the same seeds (same deck order, same dice stream until
// the players' rerolls differ) played both ways by players who think about what their dice hand
// the others. Prints a turn-by-turn log of one game both ways and totals over many games.
// Runs only when asked: BEE_COMPARE=1 swift test --filter CompareFollow

private let comparing = ProcessInfo.processInfo.environment["BEE_COMPARE"] != nil

/// The state once everyone else has answered the active player's die (table follows), each
/// following the way a steady player would. Watch games need nothing: watches go off at once.
private func settled(_ engine: Engine, _ s: GameState, active: Int) -> GameState {
    var t = s
    while case .following = t.phase, let d = t.decider, d != active,
          let next = try? engine.apply(steadyAction(engine, t, d), by: d, to: t) { t = next }
    return t
}

/// What setting watch `w` is worth to `seat`: as if it went off now.
private func watchValue(_ engine: Engine, _ s: GameState, _ seat: Int, _ w: Watch?) -> Double {
    guard let w else { return 0 }
    let cost = engine.rules.followCost
    guard s.players[seat].pollen >= cost,
          engine.followEffects(w.face, seat: seat, cost: cost, in: s).contains(w.effect) else { return 0 }
    var t = s
    t.players[seat].pollen -= cost
    engine.resolve(w.effect, face: w.face, ctx: PowerContext(seat: seat, die: nil, depth: 0), in: &t)
    return worth(engine, t, seat) - worth(engine, s, seat)
}

/// A steady player who also weighs what the others get from each die (their follows or watches)
/// and, in a watch game, sets the best watch before ending the turn. `aware: false` ignores the
/// others' answers, to count how often thinking about them changes the move.
func awareAction(_ engine: Engine, _ s: GameState, _ seat: Int, aware: Bool = true) -> Action {
    guard s.phase == .playing, seat == s.active else { return steadyAction(engine, s, seat) }
    let all = engine.legalActions(in: s, for: seat)
    let now = worth(engine, s, seat)
    func gain(_ a: Action) -> Double {
        var start = s
        if !aware, start.usesWatches { start.watches = start.watches!.map { _ in [] } }
        guard var t = try? engine.apply(a, by: seat, to: start) else { return -.infinity }
        if aware { t = settled(engine, t, active: seat) }
        return worth(engine, t, seat) - now
    }
    var best: (Action, Double)?
    for a in all {
        guard case .useDie = a else { continue }
        let g = gain(a)
        if g > (best?.1 ?? -.infinity) { best = (a, g) }
    }
    if let best, best.1 > 0.2 { return best.0 }
    let idle = s.dice.indices.filter { !s.dice[$0].used }.sorted()
    if !idle.isEmpty, engine.rerollPrice(s) == 0, engine.isLegal(.reroll(idle), in: s, for: seat) { return .reroll(idle) }
    if let w = betterWatch(engine, s, seat) { return .watches([w]) }
    return .endTurn
}

/// A watch clearly better for `seat` than the one they have, if there is one. Watching someone
/// else's turn, a watch is worth as much as the dice they hold with its face.
func betterWatch(_ engine: Engine, _ s: GameState, _ seat: Int) -> Watch? {
    guard s.usesWatches else { return nil }
    let offTurn = seat != s.active && s.phase == .playing
    func score(_ w: Watch?) -> Double {
        guard let w else { return 0 }
        let v = watchValue(engine, s, seat, w)
        return offTurn ? v * Double(s.dice.filter { !$0.used && $0.face == w.face }.count) : v
    }
    let current = score(s.watches(of: seat).first)
    let options = engine.watchOptions(for: seat, in: s).map { ($0, score($0)) }
    guard let top = options.max(by: { $0.1 < $1.1 }), top.1 > current + 0.5, [top.0] != s.watches(of: seat) else { return nil }
    return top.0
}

private struct Tally {
    var rounds = 0, winner: [Int] = [], scores: [Int] = []
    var follows = 0          // follows taken, or watches gone off
    var stops = 0            // times a player not on turn was asked to decide
    var handedClaims = 0     // meadows claimed by following someone else's die
    var heldBack = 0         // dice used differently because of what the others would get
    var dieMoves = 0
    var log: [String] = []
}

private func faceWord(_ f: Face) -> String {
    switch f {
    case .fly: "Fly"; case .nectar: "Nectar"; case .pollen: "Pollen"
    case .dance: "Dance"; case .buzz: "Buzz"; case .garden: "Garden"
    }
}

private func effectWord(_ engine: Engine, _ e: Effect, _ p: PlayerState) -> String {
    func name(_ m: Int) -> String { engine.meadow(m).name }
    switch e {
    case .fly(let b, .home, _): return "bee \(b + 1) home"
    case .fly(let b, .flower(let m), let pw): return "bee \(b + 1) → \(name(m)) flower\(pw == nil ? "" : " + power")"
    case .fly(let b, .track(let m), _): return "bee \(b + 1) → \(name(m)) track"
    case .gather: return "gather"
    case .advance(let b):
        if case .track(let m, _) = p.bees[b] { return "climb \(name(m))" }
        return "climb"
    case .usePower(let m, _): return "power of \(name(m))"
    case .grow(let r): return "grow (\(r == .nectar ? "Nectar" : "Pollen"))"
    }
}

/// `attentive`: the seats who follow along in a watch game, changing their watch to suit the
/// dice the active player holds (the others change it only on their own turn).
private func play(_ engine: Engine, players: Int, seed: UInt64, watches: Bool, attentive: Set<Int>? = nil,
                  keepLog: Bool) -> (GameState, Tally) {
    let attentive = attentive ?? Set(0..<players)
    var s = engine.newGame(hives: Array(hiveIDs.prefix(players)), seed: seed, watches: watches)
    var t = Tally()
    var moves = 0
    var turnLine = ""
    func names(_ seat: Int) -> String { "P\(seat + 1)" }
    while let seat = s.decider {
        moves += 1
        precondition(moves < 100_000, "compare game \(seed) is stuck")
        // Before each move of the active player, the attentive others look at the dice on the table.
        if s.usesWatches, s.phase == .playing, seat == s.active {
            for other in attentive where other != seat {
                if let w = betterWatch(engine, s, other), let next = try? engine.apply(.watches([w]), by: other, to: s) {
                    s = next
                    if keepLog { turnLine += " (P\(other + 1) now watches \(faceWord(w.face)): \(effectWord(engine, w.effect, s.players[other])))" }
                }
            }
        }
        let action = awareAction(engine, s, seat)
        if case .useDie = action, s.phase == .playing {
            t.dieMoves += 1
            if awareAction(engine, s, seat, aware: false) != action { t.heldBack += 1 }
        }
        if case .following = s.phase { t.stops += 1 }
        let before = s
        guard let next = try? engine.apply(action, by: seat, to: s) else { Issue.record("refused \(action)"); break }
        s = next
        // Claims made by someone other than the one whose move this was came from following.
        for p in s.players.indices where p != before.active && s.players[p].claimed.count > before.players[p].claimed.count {
            t.handedClaims += 1
            if keepLog { turnLine += " [\(names(p)) CLAIMS \(engine.meadow(s.players[p].claimed.last!).name) off \(names(before.active))'s die]" }
        }
        if keepLog {
            switch action {
            case .useDie(let i, let e):
                turnLine += " \(faceWord(before.dice[i].face)): \(effectWord(engine, e, before.players[seat]))."
                let fires = (s.watchFires ?? []).dropFirst(before.watchFires?.count ?? 0)
                for f in fires { turnLine += " {\(names(f.seat))'s watch: \(effectWord(engine, f.watch.effect, before.players[f.seat]))}" }
            case .follow(let e): turnLine += " <\(names(seat)) follows: \(effectWord(engine, e, before.players[seat]))>"
            case .pass: break
            case .reroll(let d): turnLine += " reroll \(d.count)."
            case .watches(let l): if let w = l.last { turnLine += " sets watch \(faceWord(w.face)): \(effectWord(engine, w.effect, before.players[seat]))." }
            default: break
            }
            if s.turn != before.turn || s.isOver {
                let scores = s.players.map { "\(engine.score($0))" }.joined(separator: "/")
                t.log.append("R\((before.turn - 1) / players + 1) \(names(before.active)) [\(before.dice.map { faceWord($0.face) }.joined(separator: " "))]:\(turnLine)  → scores \(scores)")
                turnLine = ""
            }
        }
    }
    t.follows = s.players.map(\.stats.follows).reduce(0, +)
    t.rounds = (s.turn - 1) / players + 1
    t.winner = s.result?.winners ?? []
    t.scores = s.result?.scores ?? []
    return (s, t)
}

@Test(.enabled(if: comparing)) func compareOneGameBothWays() {
    let engine = Engine(cards: cardSet)
    let seed: UInt64 = ProcessInfo.processInfo.environment["BEE_SEED"].flatMap(UInt64.init) ?? 3
    for watches in [false, true] {
        let (_, t) = play(engine, players: 3, seed: seed, watches: watches, keepLog: true)
        print("\n===== \(watches ? "WATCH TOKENS" : "FOLLOW AT THE TABLE"), 3 players, seed \(seed) =====")
        t.log.forEach { print($0) }
        print("RESULT: winner P\(t.winner.map { "\($0 + 1)" }.joined(separator: "+")), final \(t.scores), \(t.rounds) rounds, \(t.follows) follows, \(t.stops) times someone was asked, \(t.handedClaims) meadows claimed off another's die, \(t.heldBack) of \(t.dieMoves) dice used differently because of the others")
    }
}

@Test(.enabled(if: comparing), arguments: 2...4)
func compareManyGamesBothWays(players: Int) async {
    let engine = Engine(cards: cardSet)
    let seeds = UInt64(1)...(ProcessInfo.processInfo.environment["BEE_GAMES"].flatMap(UInt64.init) ?? 30)
    for (label, watches, attentive) in [("table   ", false, nil), ("watch   ", true, nil), ("only P1 ", true, Set([0])) as (String, Bool, Set<Int>?)] {
        let tallies = await inParallel(seeds) { play(engine, players: players, seed: $0, watches: watches, attentive: attentive, keepLog: false).1 }
        let n = Double(tallies.count)
        func avg(_ k: (Tally) -> Int) -> String { String(format: "%.1f", Double(tallies.map(k).reduce(0, +)) / n) }
        let margin = tallies.map { t -> Int in let s = t.scores.sorted(by: >); return s.count > 1 ? s[0] - s[1] : 0 }
        var bySeat = Array(repeating: 0, count: players)
        for t in tallies { for w in t.winner { bySeat[w] += 1 } }
        print("COMPARE \(players)p \(label): rounds \(avg(\.rounds)), win score \(avg { $0.scores.max() ?? 0 }), margin \(String(format: "%.1f", Double(margin.reduce(0, +)) / n)), follows \(avg(\.follows)), asked \(avg(\.stops)), claims off others' dice \(avg(\.handedClaims)), dice changed by thinking of others \(avg(\.heldBack))/\(avg(\.dieMoves)), wins by seat \(bySeat)")
    }
}
