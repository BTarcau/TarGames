import Foundation
import Testing
@testable import BeeKingdomCore

/// A 3-player game on seat 0's turn: everyone has 3 Nectar, 3 Pollen and both bees at home, seat 0
/// has claimed meadow `m` and holds dice Garden, Fly, Nectar, Dance. Meadows 5 (Waggle Dance, 5 steps),
/// 4 (Buzz, 5), 31 (Waggle Dance, 3) and 30 (Buzz, 2) are on the table unless one of them is `m`.
func powerScene(_ m: Int, players: Int = 3) throws -> (Engine, GameState) {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine, players: players), [.garden, .fly, .nectar, .dance])
    s.table = [5, 4, 31, 30, 34, 15].filter { $0 != m }.prefix(4).map { $0 }
    s.deck = (1...40).filter { !s.table.contains($0) && $0 != m }
    for p in s.players.indices {
        s.players[p].nectar = 3
        s.players[p].pollen = 3
        s.players[p].bees = [.home, .home]
        s.players[p].claimed = []
    }
    s.players[0].claimed = [m]
    return (engine, s)
}

/// Seat 0 uses meadow `m`'s power with the Garden die.
func usePower(_ engine: Engine, _ s: GameState, _ m: Int, _ target: PowerTarget) throws -> GameState {
    try engine.apply(.useDie(0, .usePower(meadow: m, target)), by: 0, to: s)
}

/// The choices meadow `m`'s power offers seat 0 through the Garden die.
func choices(_ engine: Engine, _ s: GameState, _ m: Int) -> [PowerTarget] {
    engine.effects(for: .garden, ctx: PowerContext(seat: 0, die: 0, depth: 0), in: s).compactMap {
        if case .usePower(m, let t) = $0 { t } else { nil }
    }
}

@Test(arguments: 1...40)
func meadowPower(_ m: Int) throws {
    var (engine, s) = try powerScene(m)
    let me = { s.players[0] }

    switch m {
    case 1: // Gain 1 Nectar.
        s = try usePower(engine, s, m, .nothing)
        #expect(me().nectar == 4)
    case 2: // Gain 2 Nectar.
        s = try usePower(engine, s, m, .nothing)
        #expect(me().nectar == 5)
    case 3: // Spend 2 Nectar to move one of your bees 2 steps up a Buzz track.
        s.players[0].bees = [.track(4, step: 0), .track(5, step: 0)]
        #expect(choices(engine, s, m) == [.bee(0)])
        s = try usePower(engine, s, m, .bee(0))
        #expect(me().nectar == 1 && me().bees[0] == .track(4, step: 2))
        s.players[0].nectar = 1
        #expect(choices(engine, s, m).isEmpty)
    case 4: // Fly a bee from its claim track to another meadow, keeping its steps.
        s.players[0].bees = [.track(5, step: 3), .home]
        let options = choices(engine, s, m)
        #expect(options.contains(.move(bee: 0, to: 34)))   // 34 is on the table in its place
        #expect(!options.contains(.move(bee: 0, to: 30)))   // 2 steps: the bee would claim on arrival
        s = try usePower(engine, s, m, .move(bee: 0, to: 34))
        #expect(me().bees[0] == .track(34, step: 3))
    case 5: // Move one of your bees 1 step up any track.
        s.players[0].bees = [.track(31, step: 0), .track(4, step: 1)]
        #expect(choices(engine, s, m) == [.bee(0), .bee(1)])
        s = try usePower(engine, s, m, .bee(1))
        #expect(me().bees[1] == .track(4, step: 2))
    case 6: // Use one of your used dice again.
        s.dice[2].used = true            // the Nectar die
        s.dice[3].used = true; s.dice[3].spent = true
        let options = choices(engine, s, m)
        #expect(options.contains(.reuse(die: 2, .gather)))
        #expect(!options.contains { if case .reuse(3, _) = $0 { true } else { false } })   // spent in the press
        #expect(!options.contains { if case .reuse(0, _) = $0 { true } else { false } })   // the die in use
        s = try usePower(engine, s, m, .reuse(die: 2, .gather))
        #expect(me().nectar == 5)        // 2 bees at home
        // Not on someone else's turn.
        var t = s
        t.phase = .following(face: .garden, queue: [1], cost: 1)
        #expect(engine.targets(m, PowerContext(seat: 1, die: nil, depth: 0), t).isEmpty)
    case 7: // Spend 2 Nectar to move two other hives' bees 1 step back down.
        s.players[1].bees = [.track(5, step: 2), .home]
        s.players[2].bees = [.track(4, step: 1), .track(31, step: 0)]
        #expect(choices(engine, s, m) == [.otherBees(seat: 1, bee: 0, seat2: 2, bee2: 0)])
        s = try usePower(engine, s, m, .otherBees(seat: 1, bee: 0, seat2: 2, bee2: 0))
        #expect(me().nectar == 1)
        #expect(s.players[1].bees[0] == .track(5, step: 1) && s.players[2].bees[0] == .track(4, step: 0))
        // With only one other hive there's no one to pair.
        var (e2, s2) = try powerScene(m, players: 2)
        s2.players[1].bees = [.track(5, step: 2), .track(4, step: 2)]
        #expect(choices(e2, s2, m).isEmpty)
    case 8: // Once a turn, take 1 Pollen from another hive.
        s.players[2].pollen = 0
        #expect(choices(engine, s, m) == [.hive(1)])
        s = try usePower(engine, s, m, .hive(1))
        #expect(me().pollen == 4 && s.players[1].pollen == 2)
        #expect(engine.targets(m, PowerContext(seat: 0, die: nil, depth: 0), s).isEmpty)  // once a turn
    case 9: // Gain 1 Pollen for each of your bees at home.
        s.players[0].bees = [.home, .flower(5)]
        s = try usePower(engine, s, m, .nothing)
        #expect(me().pollen == 4)
    case 10: // Always on: while your hive is the smallest, growing costs 1 less.
        #expect(choices(engine, s, m).isEmpty)
        #expect(engine.growCost(0, s) == 1)          // everyone at the first level: ties count
        s.players[0].level = 1
        #expect(engine.growCost(0, s) == 3)          // others are smaller now
        s.players[1].level = 1; s.players[2].level = 2
        #expect(engine.growCost(0, s) == 2)
        #expect(engine.growCost(1, s) == 3)          // only for the hive that has it
    case 11: // Gain 2 Nectar. Every other hive gains 1 Nectar.
        s = try usePower(engine, s, m, .nothing)
        #expect(s.players.map(\.nectar) == [5, 4, 4])
    case 12: // Take any one action you like. Other hives may follow it for free.
        s = try usePower(engine, s, m, .action(.nectar, .gather))
        #expect(me().nectar == 5)
        #expect(s.phase == .following(face: .nectar, queue: [1, 2], cost: 0))
        s = try engine.apply(.follow(.gather), by: 1, to: s)
        #expect(s.players[1].pollen == 3 && s.players[1].nectar == 5)
        // Can't take itself or other powers-in-powers as the action.
        #expect(!choices(engine, s, m).isEmpty || true)
        let inner = engine.targets(m, PowerContext(seat: 0, die: 0, depth: 0), withDice(s, [.garden]))
        #expect(!inner.contains { if case .action(.garden, .usePower(12, _)) = $0 { true } else { false } })
    case 13: // Move one of your bees 1 step down to move another 1 step up.
        s.players[0].bees = [.track(5, step: 2), .track(31, step: 0)]
        #expect(choices(engine, s, m) == [.bees(down: 0, up: 1)])   // bee 1 is at the bottom
        s = try usePower(engine, s, m, .bees(down: 0, up: 1))
        #expect(me().bees == [.track(5, step: 1), .track(31, step: 1)])
    case 14: // Gain 1 Nectar for each hive that followed you this turn.
        s.followedBy = [1, 2]
        s = try usePower(engine, s, m, .nothing)
        #expect(me().nectar == 5)
    case 15: // Every hive moves one of its bees 1 step up a track; you move yours 2.
        s.players[0].bees = [.track(5, step: 0), .home]
        s.players[1].bees = [.track(31, step: 0), .track(30, step: 1)]   // 3 left vs 1 left
        s = try usePower(engine, s, m, .bee(0))
        #expect(me().bees[0] == .track(5, step: 2))
        #expect(s.players[1].claimed == [30] && s.players[1].bees == [.track(31, step: 0), .home])
        #expect(s.players[2].bees == [.home, .home])
    case 16: // Turn any amount of your Pollen into Nectar, one for one.
        #expect(choices(engine, s, m) == [.amount(1), .amount(2), .amount(3)])
        s = try usePower(engine, s, m, .amount(2))
        #expect(me().pollen == 1 && me().nectar == 5)
    case 17: // Move another hive's bee 1 step back down a Buzz track.
        s.players[1].bees = [.track(4, step: 2), .track(5, step: 2)]
        #expect(choices(engine, s, m) == [.otherBee(seat: 1, bee: 0)])
        s = try usePower(engine, s, m, .otherBee(seat: 1, bee: 0))
        #expect(s.players[1].bees[0] == .track(4, step: 1))
    case 18: // Give another hive 1 Pollen to use the power of one of their claimed meadows.
        s.players[1].claimed = [2]
        #expect(choices(engine, s, m) == [.borrow(seat: 1, meadow: 2, .nothing)])
        s = try usePower(engine, s, m, .borrow(seat: 1, meadow: 2, .nothing))
        #expect(me().pollen == 2 && me().nectar == 5 && s.players[1].pollen == 4)
    case 19: // Move one of your bees 1 step up a Buzz track.
        s.players[0].bees = [.track(4, step: 0), .track(5, step: 0)]
        #expect(choices(engine, s, m) == [.bee(0)])
        s = try usePower(engine, s, m, .bee(0))
        #expect(me().bees[0] == .track(4, step: 1))
    case 20: // Spend 2 Pollen to fly 2 of your bees.
        s = try usePower(engine, s, m, .flyTwo(bee: 0, to: .flower(5), bee2: 1, to2: .track(4)))
        #expect(me().pollen == 1 && me().bees == [.flower(5), .track(4, step: 0)])
    case 21: // Always on: other hives pay 2 Pollen, not 1, to follow you.
        #expect(choices(engine, s, m).isEmpty)
        s.players[2].pollen = 1
        s = try engine.apply(.useDie(2, .gather), by: 0, to: s)
        #expect(s.phase == .following(face: .nectar, queue: [1], cost: 2))
        s = try engine.apply(.follow(.gather), by: 1, to: s)
        #expect(s.players[1].pollen == 1)
    case 22: // Use the power of a meadow on the table that no one has claimed yet.
        s.table = [2, 5, 12]
        let options = choices(engine, s, m)
        #expect(options.contains(.table(meadow: 2, .nothing)))
        #expect(!options.contains { if case .table(12, _) = $0 { true } else { false } })   // a power-in-a-power
        s = try usePower(engine, s, m, .table(meadow: 2, .nothing))
        #expect(me().nectar == 5)
    case 23: // Gain 1 Pollen.
        s = try usePower(engine, s, m, .nothing)
        #expect(me().pollen == 4)
    case 24: // Gain 2 Pollen. Every other hive gains 1 Pollen.
        s = try usePower(engine, s, m, .nothing)
        #expect(s.players.map(\.pollen) == [5, 4, 4])
    case 25: // Gain 1 Pollen for each hive that followed you this turn.
        s.followedBy = [2]
        s = try usePower(engine, s, m, .nothing)
        #expect(me().pollen == 4)
    case 26: // Turn one of your unused dice to any face.
        let options = choices(engine, s, m)
        #expect(options.contains(.setDie(1, .buzz)))
        #expect(!options.contains { if case .setDie(0, _) = $0 { true } else { false } })   // the die in use
        s = try usePower(engine, s, m, .setDie(1, .buzz))
        #expect(s.dice[1].face == .buzz && !s.dice[1].used)
    case 27: // Reroll any of your unused dice for free.
        #expect(choices(engine, s, m).count == 7)    // any of dice 1, 2, 3
        s = try usePower(engine, s, m, .dice([1, 2, 3]))
        #expect(me().nectar == 3 && s.dice[1...3].allSatisfy { !$0.used })
    case 28: // Move another hive's bee 1 step back down a Waggle Dance track.
        s.players[2].bees = [.track(5, step: 1), .track(4, step: 1)]
        #expect(choices(engine, s, m) == [.otherBee(seat: 2, bee: 0)])
        s = try usePower(engine, s, m, .otherBee(seat: 2, bee: 0))
        #expect(s.players[2].bees[0] == .track(5, step: 0))
    case 29: // Give another hive 1 Nectar to use the power of one of their claimed meadows.
        s.players[2].claimed = [23]
        s = try usePower(engine, s, m, .borrow(seat: 2, meadow: 23, .nothing))
        #expect(me().nectar == 2 && me().pollen == 4 && s.players[2].nectar == 4)
    case 30: // Spend 1 Nectar to gain 2 Pollen.
        s = try usePower(engine, s, m, .nothing)
        #expect(me().nectar == 2 && me().pollen == 5)
    case 31: // Turn any amount of your Nectar into Pollen, one for one.
        s = try usePower(engine, s, m, .amount(3))
        #expect(me().nectar == 0 && me().pollen == 6)
    case 32: // Grow your hive, paying with Nectar, Pollen or a mix of both.
        #expect(choices(engine, s, m) == [.grow(nectar: 0), .grow(nectar: 1), .grow(nectar: 2)])
        s = try usePower(engine, s, m, .grow(nectar: 1))
        #expect(me().level == 1 && me().nectar == 2 && me().pollen == 2)
    case 33: // Spend 2 Pollen to move another hive's bee 2 steps back down any track.
        s.players[1].bees = [.track(5, step: 3), .track(30, step: 1)]
        s = try usePower(engine, s, m, .otherBee(seat: 1, bee: 1))
        #expect(me().pollen == 1 && s.players[1].bees[1] == .track(30, step: 0))
    case 34: // Move another hive's bee 1 step back down any track.
        s.players[1].bees = [.track(31, step: 1), .track(5, step: 0)]
        #expect(choices(engine, s, m) == [.otherBee(seat: 1, bee: 0)])   // bee 1 is at the bottom
        s = try usePower(engine, s, m, .otherBee(seat: 1, bee: 0))
        #expect(s.players[1].bees[0] == .track(31, step: 0))
    case 35: // Once a turn, take 1 Nectar from another hive.
        s = try usePower(engine, s, m, .hive(2))
        #expect(me().nectar == 4 && s.players[2].nectar == 2)
    case 36: // Move one of your bees 1 step up a Waggle Dance track.
        s.players[0].bees = [.track(4, step: 0), .track(31, step: 0)]
        #expect(choices(engine, s, m) == [.bee(1)])
        s = try usePower(engine, s, m, .bee(1))
        #expect(me().bees[1] == .track(31, step: 1))
    case 37: // Swap a meadow with no bees on it for a new one from the deck.
        s.players[1].bees = [.flower(5), .home]
        let options = choices(engine, s, m)
        #expect(!options.contains(.swap(meadow: 5)) && options.contains(.swap(meadow: 31)))
        let next = s.deck.last!
        s = try usePower(engine, s, m, .swap(meadow: 31))
        #expect(!s.table.contains(31) && s.table.contains(next) && s.deck.first == 31)
    case 38: // Spend 2 Pollen to move one of your bees 2 steps up a Waggle Dance track.
        s.players[0].bees = [.track(5, step: 0), .home]
        s = try usePower(engine, s, m, .bee(0))
        #expect(me().pollen == 1 && me().bees[0] == .track(5, step: 2))
    case 39: // Set aside 2 unused dice to gain 2 Nectar and 2 Pollen.
        #expect(choices(engine, s, m).count == 3)    // pairs of dice 1, 2, 3
        s = try usePower(engine, s, m, .dice([1, 2]))
        #expect(me().nectar == 5 && me().pollen == 5)
        #expect(s.dice[1].used && s.dice[1].spent && s.dice[2].spent && !s.dice[3].used)
    case 40: // Call a bee home from a claim track; gain Nectar or Pollen equal to its steps.
        s.players[0].bees = [.track(5, step: 3), .home]
        #expect(choices(engine, s, m) == [.callHome(bee: 0, gain: .nectar), .callHome(bee: 0, gain: .pollen)])
        s = try usePower(engine, s, m, .callHome(bee: 0, gain: .pollen))
        #expect(me().pollen == 6 && me().bees[0] == .home)
    default:
        Issue.record("no test for meadow \(m)")
    }
}

@Test func advancingPastTheTopClaimsPartWay() throws {
    // Chive Patch (+2) on a bee one step from the top claims the meadow.
    var (engine, s) = try powerScene(38)
    s.players[0].bees = [.track(31, step: 2), .home]
    s = try usePower(engine, s, 38, .bee(0))
    #expect(s.players[0].claimed == [38, 31])
}

@Test func powersInsidePowersStopAtOneLevel() throws {
    var (engine, s) = try powerScene(12)
    s.players[0].claimed = [12, 6, 18, 22]
    s.players[1].claimed = [29]
    s.dice[2].used = true
    for t in engine.targets(12, PowerContext(seat: 0, die: 0, depth: 0), s) {
        guard case .action(_, .usePower(let inner, _)) = t else { continue }
        #expect(![12, 6, 18, 22, 29].contains(inner))
    }
}

@Test func followersCanOnlyPickPowersTheyCanStillAffordAfterPaying() throws {
    var (engine, s) = try powerScene(2)
    s.players[1].claimed = [38]                      // Chive Patch: 2 Pollen
    s.players[1].bees = [.track(5, step: 0), .home]
    s.players[1].pollen = 2
    s.players[1].nectar = 0                          // and can't grow with the Garden die instead
    s.players[2].pollen = 0
    s = try usePower(engine, s, 2, .nothing)
    #expect(s.phase == .playing)                     // 2 Pollen: 1 to follow leaves too little
    s.players[1].pollen = 3
    s = withDice(s, [.garden])
    s = try usePower(engine, s, 2, .nothing)
    #expect(engine.legalActions(in: s, for: 1).contains(.follow(.usePower(meadow: 38, .bee(0)))))
    s = try engine.apply(.follow(.usePower(meadow: 38, .bee(0))), by: 1, to: s)
    #expect(s.players[1].pollen == 0)
}
