import Foundation
import Testing
@testable import BeeKingdomCore

/// A watch game past mission picks, on seat 0's first turn.
private func startedWatching(_ engine: Engine, players: Int = 2, seed: UInt64 = 1) throws -> GameState {
    var s = engine.newGame(hives: Array(hiveIDs.prefix(players)), seed: seed, watches: true)
    for seat in 0..<players { s = try engine.apply(.keepMission(0), by: seat, to: s) }
    return s
}

/// Seat 0 and seat 1 each have a bee on the same Waggle Dance track; seat 1's is `fromTop` climbs
/// from claiming it, and seat 1 watches Dance with that bee. Seat 0 holds `dice`.
private func danceSetup(_ engine: Engine, pollen: Int = 3, fromTop: Int = 1, dice: [Face] = [.dance],
                        length: Int? = nil) throws -> (GameState, meadow: Int, watch: Watch) {
    var s = try startedWatching(engine)
    let m = try #require(s.table.first { engine.meadow($0).track == .waggleDance && engine.length($0) >= (length ?? 1) })
    s.players[0].bees[0] = .track(m, step: 0)
    s.players[1].bees[0] = .track(m, step: engine.length(m) - fromTop)
    s.players[1].pollen = pollen
    let w = Watch(face: .dance, effect: .advance(bee: 0), meadow: m)
    s.watches![1] = [w]
    return (withDice(s, dice), m, w)
}

@Test func aWatchGoesOffWhenAnotherHiveUsesItsFace() throws {
    let engine = Engine(cards: cardSet)
    let (s, m, w) = try danceSetup(engine)
    let after = try engine.apply(.useDie(0, .advance(bee: 0)), by: 0, to: s)
    // Seat 0's dance handed seat 1 the claim, with nobody asked anything.
    #expect(after.phase == .playing && after.active == 0)
    #expect(after.players[1].claimed == [m])
    #expect(after.players[1].pollen == 3 - engine.rules.followCost)
    #expect(after.players[1].stats.follows == 1)
    #expect(after.followedBy == [1])
    #expect(after.watches(of: 1) == [w], "a watch stays set after it goes off")
    #expect(after.watchFires == [WatchFire(seat: 1, watch: w, cost: engine.rules.followCost)])
    // The claim sent seat 0's bee home too.
    #expect(after.players[0].bees[0] == .home)
}

@Test func aWatchGoesOffForEveryDieWithItsFace() throws {
    let engine = Engine(cards: cardSet)
    let (s, m, _) = try danceSetup(engine, fromTop: 3, dice: [.dance, .dance], length: 4)
    var t = try engine.apply(.useDie(0, .advance(bee: 0)), by: 0, to: s)
    t = try engine.apply(.useDie(1, .advance(bee: 0)), by: 0, to: t)
    #expect(t.players[1].bees[0] == .track(m, step: engine.length(m) - 1), "climbed twice")
    #expect(t.players[1].pollen == 3 - 2 * engine.rules.followCost, "paid each time")
    #expect(t.watchFires?.count == 2)
}

@Test func aWatchWaitsWhenItCantGoOff() throws {
    let engine = Engine(cards: cardSet)
    // No Pollen to pay: nothing happens and the watch stays.
    let (poor, _, _) = try danceSetup(engine, pollen: 0)
    let a = try engine.apply(.useDie(0, .advance(bee: 0)), by: 0, to: poor)
    #expect(a.players[1].claimed.isEmpty && !a.watches(of: 1).isEmpty && a.watchFires == [])
    // Another face: nothing happens either.
    var (s, _, _) = try danceSetup(engine)
    s = withDice(s, [.nectar])
    let b = try engine.apply(.useDie(0, .gather), by: 0, to: s)
    #expect(b.players[1].claimed.isEmpty && !b.watches(of: 1).isEmpty)
}

@Test func aClimbWatchOnlyClimbsTheMeadowItWasSetFor() throws {
    let engine = Engine(cards: cardSet)
    var (s, m, _) = try danceSetup(engine)
    // Seat 1's bee has moved to another Dance track since the watch was set.
    let other = try #require(s.table.first { $0 != m && engine.meadow($0).track == .waggleDance })
    s.players[1].bees[0] = .track(other, step: 0)
    let after = try engine.apply(.useDie(0, .advance(bee: 0)), by: 0, to: s)
    #expect(after.players[1].bees[0] == .track(other, step: 0))
    #expect(after.watchFires == [])
}

@Test func aWatchChangedDuringAnotherTurnCountsAtOnce() throws {
    let engine = Engine(cards: cardSet)
    var (s, _, _) = try danceSetup(engine, dice: [.dance, .nectar])
    // Seat 1 sees seat 0's Nectar die and switches to watching Nectar mid-turn.
    let nectar = Watch(face: .nectar, effect: .gather)
    #expect(engine.watchActions(for: 1, in: s).contains(.watches(s.watches(of: 1) + [nectar])))
    #expect(engine.isLegal(.watches([nectar]), in: s, for: 1))
    s = try engine.apply(.watches([nectar]), by: 1, to: s)
    #expect(s.watches(of: 1) == [nectar] && s.active == 0)
    s = try engine.apply(.useDie(1, .gather), by: 0, to: s)
    #expect(s.watchFires?.map(\.seat) == [1])
}

@Test func watchesOfferEverythingButMeadowPowers() throws {
    let engine = Engine(cards: cardSet)
    let s = try startedWatching(engine)
    let sets = engine.legalActions(in: s, for: 0).filter(\.isWatch)
    #expect(!sets.isEmpty)
    // Gathering both resources, flying and growing are all offered; meadow powers never are.
    let added = sets.compactMap { if case .watches(let l) = $0 { l.last } else { nil } }
    let faces = Set(added.map(\.face))
    #expect(faces.isSuperset(of: [.fly, .nectar, .pollen, .garden]))
    for w in added {
        if case .fly(_, _, let power) = w.effect { #expect(power == nil) }
        if case .usePower = w.effect { Issue.record("a watch can't use a meadow power") }
    }
    let w = Watch(face: .pollen, effect: .gather)
    let set = try engine.apply(.watches([w]), by: 0, to: s)
    #expect(set.watches(of: 0) == [w])
    #expect(engine.legalActions(in: set, for: 0).contains(.watches([])))
    #expect(try engine.apply(.watches([]), by: 0, to: set).watches(of: 0) == [])
    // Not anyone's watch before the missions are kept.
    let fresh = engine.newGame(hives: Array(hiveIDs.prefix(2)), seed: 1, watches: true)
    #expect(engine.watchActions(for: 1, in: fresh).isEmpty)
}

@Test func gamesWithoutWatchesOfferNone() throws {
    let engine = Engine(cards: cardSet)
    let s = try started(engine)
    #expect(!s.usesWatches)
    #expect(!engine.legalActions(in: s, for: 0).contains { $0.isWatch })
    #expect(engine.watchActions(for: 1, in: s).isEmpty)
    #expect(throws: EngineError.self) { try engine.apply(.watches([Watch(face: .pollen, effect: .gather)]), by: 1, to: s) }
}

@Test func anOnlineWatchGameNeverStopsToFollow() throws {
    let engine = Engine(cards: cardSet)
    var s = engine.newOnlineGame(hives: Array(hiveIDs.prefix(3)), seed: 7, followEachDie: false, watches: true)
    #expect(s.usesWatches && !s.followsAfterTurn)
    var chooser = SeededRandom(seed: 70)
    var moves = 0
    while let seat = s.decider, moves < 20_000 {
        #expect(!s.phase.isFollowing)
        s = try engine.apply(randomAction(engine, s, seat, &chooser), by: seat, to: s)
        moves += 1
    }
    #expect(s.isOver)
}

@Test(arguments: 2...5)
func randomWatchGamesAlwaysFinish(players: Int) async {
    let engine = Engine(cards: cardSet)
    let games = await inParallel(TestDepth.seeds(200)) { seed in
        playRandomGame(engine, players: players, seed: seed &+ 70_000, check: seed <= 30, watches: true)
    }
    var fired = 0
    for (seed, s) in zip(TestDepth.seeds(200), games) {
        #expect(s.result.map { !$0.winners.isEmpty } == true, "seed \(seed) never ended")
        fired += s.players.map(\.stats.follows).reduce(0, +)
    }
    #expect(fired > 0, "no watch ever went off")
}

@Test func anOnlineWatchIsUsedUpWhenItGoesOff() throws {
    let engine = Engine(cards: cardSet)
    var host = OnlineHost(engine: engine, match: newTestMatch(engine, seed: 3))
    for seat in 0..<3 {
        try host.receive(SeatMove(seat: seat, action: .keepMission(0), move: host.match.moves), from: seat, now: t0, watches: nil)
    }
    var m = host.match
    m.state = withDice(m.state, [.nectar, .nectar])
    for seat in 0..<3 { m.state.players[seat].pollen = 3 }
    host = OnlineHost(engine: engine, match: m)
    // Seat 1 and seat 2 both watch for Sip Nectar (their bees at home bring Nectar).
    let w = Watch(face: .nectar, effect: .gather)
    #expect(engine.watchCanGoOff(w, seat: 1, in: host.match.state))
    let book: [WatchStack] = [[], [w], [w]]
    let fires = try host.receive(SeatMove(seat: 0, action: .useDie(0, .gather), move: host.match.moves), from: 0, now: t0, watches: book)
    #expect(fires.map(\.seat) == [1, 2])
    #expect(host.match.state.watches == [[], [], []])
    #expect(host.match.state.players[1].pollen == 2)
    // The second Nectar die sets nothing off: both were used up.
    let again = try host.receive(SeatMove(seat: 0, action: .useDie(1, .gather), move: host.match.moves), from: 0, now: t0,
                                 watches: host.match.state.watches)
    #expect(again.isEmpty)
}

@Test func withTheWatchServerOutOfReachNoWatchGoesOff() throws {
    let engine = Engine(cards: cardSet)
    var host = OnlineHost(engine: engine, match: newTestMatch(engine, seed: 3))
    for seat in 0..<3 {
        try host.receive(SeatMove(seat: seat, action: .keepMission(0), move: host.match.moves), from: seat, now: t0, watches: nil)
    }
    let w = Watch(face: .nectar, effect: .gather)
    var m = host.match
    m.state = withDice(m.state, [.nectar])
    m.state.players[1].pollen = 3
    m.state.watches = [[], [w], []]
    host = OnlineHost(engine: engine, match: m)
    let before = host.match.moves
    let fires = try host.receive(SeatMove(seat: 0, action: .useDie(0, .gather), move: before), from: 0, now: t0, watches: nil)
    #expect(fires.isEmpty && host.match.state.players[1].pollen == 3)
    // The game keeps the watch it knew of, and notes the move.
    #expect(host.match.state.watches == [[], [w], []])
    #expect(host.match.unwatched == [before])
}

@Test func watchesThatCantGoOffAreMarked() throws {
    let engine = Engine(cards: cardSet)
    var s = try startedWatching(engine)
    // Sip Nectar brings something (bees at home); Dust Pollen with no bee at a Pollen meadow
    // would only cost the Pollen, so it can't go off.
    let nectar = Watch(face: .nectar, effect: .gather)
    let pollen = Watch(face: .pollen, effect: .gather)
    s.players[1].pollen = 1
    #expect(engine.watchCanGoOff(nectar, seat: 1, in: s))
    #expect(!engine.watchCanGoOff(pollen, seat: 1, in: s))
    // No Pollen: nothing can go off.
    s.players[1].pollen = 0
    #expect(engine.watchOptions(for: 1, in: s).allSatisfy { !engine.watchCanGoOff($0, seat: 1, in: s) })
    // A grow they can't afford is offered but can't go off.
    s.players[1].pollen = 1
    s.players[1].nectar = 0
    let grow = Watch(face: .garden, effect: .grow(pay: .nectar))
    #expect(engine.watchOptions(for: 1, in: s).contains(grow))
    #expect(!engine.watchCanGoOff(grow, seat: 1, in: s))
    s.players[1].nectar = try #require(engine.growCost(1, s))
    #expect(engine.watchCanGoOff(grow, seat: 1, in: s))
}

@Test func beeMovesListBeesAtHomeFirstAndOnTracksLast() throws {
    let engine = Engine(cards: cardSet)
    var s = try startedWatching(engine)
    let m = s.table
    s.players[1].bees = [.track(m[0], step: 0), .flower(m[1]), .home, .track(m[2], step: 0)]
    func from(_ e: Effect) -> Int? { if case .fly(let b, _, _) = e { b } else { nil } }
    var seen: [Int] = []
    for b in engine.effects(for: .fly, seat: 1, in: s).compactMap(from) where seen.last != b { seen.append(b) }
    #expect(seen == [2, 1, 0, 3], "home, then flower, then tracks")
    var watched: [Int] = []
    for b in engine.watchOptions(for: 1, in: s).map(\.effect).compactMap(from) where watched.last != b { watched.append(b) }
    #expect(watched == [2, 1, 0, 3])
}

@Test func movesThatChangeNothingAreLeftOut() throws {
    let engine = Engine(cards: cardSet)
    var s = try startedWatching(engine)
    let pollenFlower = try #require(s.table.first { engine.meadow($0).res == .pollen })
    // One bee on a Pollen flower: following a Pollen die pays 1 Pollen to gather 1 back.
    s.players[1].bees = s.players[1].bees.map { _ in .home }
    s.players[1].bees[0] = .flower(pollenFlower)
    s.players[1].pollen = 2
    #expect(!engine.followEffects(.pollen, seat: 1, cost: 1, in: s).contains(.gather))
    #expect(!engine.watchCanGoOff(Watch(face: .pollen, effect: .gather), seat: 1, in: s))
    // Two bees there: 2 back for 1 is a gain.
    let other = try #require(s.table.first { $0 != pollenFlower && engine.meadow($0).res == .pollen })
    s.players[1].bees[1] = .flower(other)
    #expect(engine.followEffects(.pollen, seat: 1, cost: 1, in: s).contains(.gather))
    // On your own turn, gathering Pollen with no bee on a Pollen flower is no move.
    var mine = withDice(s, [.pollen])
    mine.players[0].bees = mine.players[0].bees.map { _ in .home }
    #expect(!engine.legalActions(in: mine, for: 0).contains(.useDie(0, .gather)))
}

// MARK: - Stacked watches

@Test func aHiveKeepsOneWatchForEachFollowCostOfPollen() throws {
    let engine = Engine(cards: cardSet)
    var s = try startedWatching(engine)
    let nectar = Watch(face: .nectar, effect: .gather)
    s.players[1].pollen = 2 * engine.rules.followCost
    #expect(engine.maxWatches(for: 1, in: s) == 2)
    #expect(engine.isLegal(.watches([nectar, nectar]), in: s, for: 1), "the same watch twice")
    #expect(!engine.isLegal(.watches([nectar, nectar, nectar]), in: s, for: 1), "no Pollen for a third")
    s = try engine.apply(.watches([nectar, nectar]), by: 1, to: s)
    // Adding is offered no more; taking one away is.
    #expect(!engine.watchActions(for: 1, in: s).contains { if case .watches(let l) = $0 { l.count > 2 } else { false } })
    #expect(engine.watchActions(for: 1, in: s).contains(.watches([nectar])))
    // Pollen spent since doesn't take a watch away.
    s.players[1].pollen = 0
    #expect(engine.isLegal(.watches([nectar]), in: s, for: 1))
    #expect(engine.isLegal(.watches([nectar, Watch(face: .pollen, effect: .gather)]), in: s, for: 1), "swapping one is fine")
    #expect(!engine.isLegal(.watches([nectar, nectar, nectar]), in: s, for: 1), "but not a third")
}

@Test func oneDieSetsOffOneWatchOfEachHive() throws {
    let engine = Engine(cards: cardSet)
    var s = try startedWatching(engine)
    let nectar = Watch(face: .nectar, effect: .gather)
    s.players[1].pollen = 3
    s.watches![1] = [nectar, nectar]
    s.watchesUsedUp = true
    s = withDice(s, [.nectar, .nectar, .nectar])
    s = try engine.apply(.useDie(0, .gather), by: 0, to: s)
    #expect(s.watchFires?.count == 1 && s.watches(of: 1) == [nectar], "one went off, one is left")
    s = try engine.apply(.useDie(1, .gather), by: 0, to: s)
    #expect(s.watchFires?.count == 2 && s.watches(of: 1) == [])
    s = try engine.apply(.useDie(2, .gather), by: 0, to: s)
    #expect(s.watchFires?.count == 2, "none left for the third")
    #expect(s.players[1].pollen == 3 - 2 * engine.rules.followCost)
}

@Test func twoClimbWatchesOnOneBeeClimbItTwice() throws {
    let engine = Engine(cards: cardSet)
    var (s, m, w) = try danceSetup(engine, fromTop: 3, dice: [.dance, .dance], length: 4)
    s.watches![1] = [w, w]
    s.watchesUsedUp = true
    s = try engine.apply(.useDie(0, .advance(bee: 0)), by: 0, to: s)
    s = try engine.apply(.useDie(1, .advance(bee: 0)), by: 0, to: s)
    #expect(s.players[1].bees[0] == .track(m, step: engine.length(m) - 1))
    #expect(s.watches(of: 1) == [])
}

@Test func aWatchThatCantGoOffLetsTheNextOneGo() throws {
    let engine = Engine(cards: cardSet)
    var (s, m, w) = try danceSetup(engine)
    // The first Dance watch is for a meadow the bee has left; the second is for where it is now.
    let other = try #require(s.table.first { $0 != m && engine.meadow($0).track == .waggleDance })
    let stale = Watch(face: .dance, effect: .advance(bee: 0), meadow: other)
    s.watches![1] = [stale, w]
    s = try engine.apply(.useDie(0, .advance(bee: 0)), by: 0, to: s)
    #expect(s.watchFires?.map(\.watch) == [w])
}

@Test func oldSavesWithOneWatchStillLoad() throws {
    let w = Watch(face: .nectar, effect: .gather)
    let one = try JSONEncoder().encode(w)
    let old = "[null, \(String(decoding: one, as: UTF8.self))]"
    let stacks = try JSONDecoder().decode([WatchStack].self, from: Data(old.utf8))
    #expect(stacks == [[], [w]])
    let again = try JSONDecoder().decode([WatchStack].self, from: JSONEncoder().encode(stacks))
    #expect(again == stacks)
}

@Test func noneOrOneWatchIsWrittenTheWayOlderAppsReadIt() throws {
    let one = Watch(face: .nectar, effect: .gather)
    let text = String(decoding: try JSONEncoder().encode([WatchStack([]), WatchStack([one]), WatchStack([one, one])]), as: UTF8.self)
    #expect(text.hasPrefix("[null,{"), "none is null, one is a single watch")
    let back = try JSONDecoder().decode([WatchStack].self, from: Data(text.utf8))
    #expect(back.map(\.list.count) == [0, 1, 2])
}

@Test func aClimbWatchOnAClaimedMeadowHasExpired() throws {
    let engine = Engine(cards: cardSet)
    var (s, m, w) = try danceSetup(engine)
    let nectar = Watch(face: .nectar, effect: .gather)
    s.watches![1] = [w, nectar]
    #expect(engine.expiredWatches(of: 1, in: s).isEmpty, "the meadow is still on the table")
    // Seat 1's watch climbs to the top and claims the meadow: that watch can never go off again.
    s = try engine.apply(.useDie(0, .advance(bee: 0)), by: 0, to: s)
    #expect(s.players[1].claimed == [m] && !s.table.contains(m))
    #expect(engine.expiredWatches(of: 1, in: s) == [w])
    // Dropping it is allowed at once.
    s = try engine.apply(.watches([nectar]), by: 1, to: s)
    #expect(s.watches(of: 1) == [nectar] && engine.expiredWatches(of: 1, in: s).isEmpty)
}
