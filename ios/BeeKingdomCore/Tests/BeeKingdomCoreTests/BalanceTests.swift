import Foundation
import Testing
@testable import BeeKingdomCore

// Balance: how the game goes for a player who plays sensibly, which the aimless random player
// can't show. `steadyAction` looks one move ahead and takes whatever leaves its hive best off:
// points first, then bees well up their claim tracks, then Nectar and Pollen in hand. It never
// peeks at dice to come: ending the turn and rerolling are judged by rule of thumb.
// The tests print win rates and game lengths to read, and only fail if a game doesn't finish.

/// How well off `seat` is in `s`.
private func worth(_ engine: Engine, _ s: GameState, _ seat: Int) -> Double {
    func standing(_ p: PlayerState) -> Double {
        var w = Double(engine.score(p)) * 10 + Double(p.level) * 6
        for spot in p.bees {
            switch spot {
            case .track(let m, let step): w += Double(engine.value(m)) * 8 * Double(step + 1) / Double(engine.length(m) + 1)
            case .flower: w += 0.6
            case .home: break
            }
        }
        return w + Double(min(p.nectar, 5)) * 0.9 + Double(min(p.pollen, 5)) * 0.9
    }
    var w = standing(s.players[seat])
    for p in s.players where p.seat != seat { w -= standing(p) * 0.35 }
    return w
}

func steadyAction(_ engine: Engine, _ s: GameState, _ seat: Int) -> Action {
    let all = engine.legalActions(in: s, for: seat)
    precondition(!all.isEmpty, "no legal action for the deciding player")
    let now = worth(engine, s, seat)
    func gain(_ a: Action) -> Double {
        guard let t = try? engine.apply(a, by: seat, to: s) else { return -.infinity }
        return worth(engine, t, seat) - now
    }
    switch s.phase {
    case .choosingMission:
        return all[0]
    case .waspDie:
        return .letWaspGo
    case .following:
        let follows = all.filter { if case .follow = $0 { true } else { false } }.map { ($0, gain($0)) }
        if let best = follows.max(by: { $0.1 < $1.1 }), best.1 > 0.5 { return best.0 }
        return .pass
    case .playing:
        var best: [Int: (Action, Double)] = [:]
        for a in all {
            guard case .useDie(let i, _) = a else { continue }
            let g = gain(a)
            if g > (best[i]?.1 ?? -.infinity) { best[i] = (a, g) }
        }
        if let top = best.values.max(by: { $0.1 < $1.1 }), top.1 > 0.2 { return top.0 }
        // Nothing worth doing with these dice: roll the idle ones again while that's free.
        let idle = s.dice.indices.filter { !s.dice[$0].used }.sorted()
        if !idle.isEmpty, engine.rerollPrice(s) == 0, engine.isLegal(.reroll(idle), in: s, for: seat) { return .reroll(idle) }
        return .endTurn
    case .over:
        return all[0]
    }
}

private func playSteady(_ engine: Engine, from start: GameState, seed: UInt64) -> GameState {
    var s = start
    var moves = 0
    while let seat = s.decider {
        moves += 1
        precondition(moves < 100_000, "steady game \(seed) is stuck")
        guard let next = try? engine.apply(steadyAction(engine, s, seat), by: seat, to: s) else {
            Issue.record("seed \(seed): a steady move was refused")
            return s
        }
        s = next
    }
    return s
}

@Test(.fullRunOnly, arguments: 0..<4)
func aSteadyPlayerAgainstEachNest(strength: Int) async {
    let engine = Engine(cards: cardSet)
    let seeds = TestDepth.seeds(200)
    let games = await inParallel(seeds) { seed in
        playSteady(engine, from: engine.newSoloGame(hive: hiveIDs[Int(seed % UInt64(hiveIDs.count))], strength: strength, seed: seed &+ 90_000), seed: seed)
    }
    var wins = 0, rounds = 0, yours = 0, nests = 0
    var ends: [String: Int] = [:]
    for s in games {
        guard let result = s.result, let end = result.solo else { Issue.record("a steady solo game never ended"); return }
        if !result.nestWon { wins += 1 }
        ends[end.rawValue, default: 0] += 1
        rounds += s.turn / 2
        yours += result.scores[0]; nests += result.scores[1]
    }
    let n = games.count
    print("BALANCE solo \(cardSet.paperNest.strengths[strength].name): a steady player won \(wins) of \(n) (\(wins * 100 / n)%), \(rounds / n) rounds, scores \(yours / n) to \(nests / n), ends \(ends.sorted { $0.key < $1.key })")
}

@Test(.fullRunOnly, arguments: 2...4)
func steadyPlayersAgainstEachOther(players: Int) async {
    let engine = Engine(cards: cardSet)
    let seeds = TestDepth.seeds(200)
    let games = await inParallel(seeds) { seed in
        playSteady(engine, from: engine.newGame(hives: Array(hiveIDs.prefix(players)), seed: seed &+ 70_000), seed: seed)
    }
    var rounds = 0, winsBySeat = Array(repeating: 0, count: players), top = 0, grows = 0, follows = 0
    for s in games {
        guard let result = s.result else { Issue.record("a steady game never ended"); return }
        rounds += (s.turn - 1) / players + 1
        for w in result.winners { winsBySeat[w] += 1 }
        top += result.scores.max() ?? 0
        grows += s.players.map(\.level).reduce(0, +)
        follows += s.players.map(\.stats.follows).reduce(0, +)
    }
    let n = games.count
    print("BALANCE \(players) players: \(rounds / n) rounds, winning score \(top / n), wins by seat \(winsBySeat), hive level \(String(format: "%.1f", Double(grows) / Double(n * players))) on average, \(follows / n) follows a game")
}
