import Foundation
import Testing
@testable import BeeKingdomCore

let cardSet = try! CardSet.load(from: cardsURL)
let hiveIDs = cardSet.hives.map(\.id)

/// A game past mission picks, on seat 0's first turn.
func started(_ engine: Engine, players: Int = 2, seed: UInt64 = 1) throws -> GameState {
    var s = engine.newGame(hives: Array(hiveIDs.prefix(players)), seed: seed)
    for seat in 0..<players { s = try engine.apply(.keepMission(0), by: seat, to: s) }
    return s
}

/// Sets the active player's dice.
func withDice(_ s: GameState, _ faces: [Face]) -> GameState {
    var s = s
    s.dice = faces.map { Die(face: $0) }
    return s
}

/// A meadow on the table whose track is this kind.
func tableMeadow(_ engine: Engine, _ s: GameState, track: ClaimTrack) -> Int? {
    s.table.first { engine.meadow($0).track == track }
}

func missionIndex(_ name: String) -> Int { cardSet.missions.firstIndex { $0.name == name }! }

/// Meadows off the table worth exactly `total` points together (largest first).
func meadowsWorth(_ total: Int, in s: GameState) -> [Int] {
    var left = total, out: [Int] = []
    for m in cardSet.meadows.filter({ !s.table.contains($0.num) }).sorted(by: { $0.points! > $1.points! }) where m.points! <= left {
        out.append(m.num); left -= m.points!
        if left == 0 { break }
    }
    precondition(left == 0)
    return out
}

// MARK: - Card data

@Test func everyMeadowHasNumbersAndAPower() {
    for m in cardSet.meadows {
        #expect(m.points != nil && m.trackLen != nil && m.power != nil && m.originalCard != nil, "\(m.name)")
        #expect(MeadowPowers.table[m.num] != nil, "\(m.name) has no power in MeadowPowers")
    }
    #expect(Set(MeadowPowers.table.keys) == Set(1...40))
    #expect(Set(MeadowPowers.table.filter { $0.value.isAlwaysOn }.keys) == [10, 21])
}

@Test func pointsFollowTrackLength() {
    let byLength = [1: 1, 2: 2, 3: 3, 4: 5, 5: 7]
    for m in cardSet.meadows { #expect(byLength[m.trackLen!] == m.points, "\(m.name)") }
}

/// The resource or track a power names matches its wording on the card.
@Test func powersMatchTheirWording() {
    func name(_ r: Resource) -> String { r == .nectar ? "Nectar" : "Pollen" }
    for m in cardSet.meadows {
        let text = m.power!
        switch MeadowPowers.table[m.num]! {
        case .gain(let r, let n): #expect(text == "Gain \(n) \(name(r)).", "\(m.name)")
        case .gainAndShare(let r), .steal(let r), .perFollower(let r), .perBeeHome(let r), .borrow(let r):
            #expect(text.contains(name(r)), "\(m.name)")
        case .advance(let t, let steps, _), .pushBack(let t, let steps, _):
            #expect(text.contains(steps == 1 ? "1 step" : "\(steps) steps"), "\(m.name)")
            if let t { #expect(text.contains(t.name), "\(m.name)") } else { #expect(text.contains("any track"), "\(m.name)") }
        case .convert(let from, let to): #expect(text.contains("your \(name(from)) into \(name(to))"), "\(m.name)")
        default: break
        }
    }
}

@Test func missionsAreTheTwelveTheEngineKnows() {
    #expect(cardSet.missions.map(\.name) == ["Big Bouquet", "Royal Jelly", "Nectar Hoarder", "Pollen Packer",
        "First Light", "Home by Dusk", "Loudest Buzz", "Dance Captain", "Quiet Corner", "Busy Bees",
        "Perfect Balance", "Full Combs"])
    #expect(Set(cardSet.missions.map(\.name)) == Engine.missionNames)
    for m in cardSet.missions { #expect(m.bonus != nil, "\(m.name)") }
}

// MARK: - Setup

@Test func setupDealsTableMissionsAndResources() {
    let engine = Engine(cards: cardSet)
    for n in 1...5 {
        let s = engine.newGame(hives: Array(hiveIDs.prefix(n)), seed: 7)
        #expect(s.table.count == n + 2)
        #expect(s.table.count + s.deck.count == 40)
        #expect(Set(s.table + s.deck).count == 40)
        #expect(s.phase == .choosingMission(seat: 0))
        let dealt = s.players.flatMap(\.missionChoices)
        #expect(dealt.count == 2 * n && Set(dealt).count == dealt.count)
        for p in s.players {
            #expect(p.nectar == 2 && p.pollen == 1 && p.level == 0)
            #expect(p.bees == [.home, .home])
        }
    }
}

@Test func missionsAreKeptInSeatOrderThenSeatZeroRolls() throws {
    let engine = Engine(cards: cardSet)
    var s = engine.newGame(hives: ["amber", "clover", "heather"], seed: 3)
    #expect(throws: EngineError.notYourTurn) { try engine.apply(.keepMission(0), by: 1, to: s) }
    let second = s.players[0].missionChoices[1]
    s = try engine.apply(.keepMission(1), by: 0, to: s)
    #expect(s.players[0].mission == second)
    s = try engine.apply(.keepMission(0), by: 1, to: s)
    s = try engine.apply(.keepMission(0), by: 2, to: s)
    #expect(s.phase == .playing && s.active == 0 && s.turn == 1)
    #expect(s.dice.count == 4)
}

@Test func sameSeedSameGame() {
    let engine = Engine(cards: cardSet)
    let a = playRandomGame(engine, players: 3, seed: 42)
    let b = playRandomGame(engine, players: 3, seed: 42)
    let c = playRandomGame(engine, players: 3, seed: 43)
    #expect(a == b)
    #expect(a != c)
}

// MARK: - Dice

@Test func flyThenDanceUpTheTrackClaimsTheMeadow() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 1)
    let m = try #require(tableMeadow(engine, s, track: .waggleDance))
    let len = engine.length(m)
    s = withDice(s, [.fly] + Array(repeating: .dance, count: len))
    s = try engine.apply(.useDie(0, .fly(bee: 0, to: .track(m), power: nil)), by: 0, to: s)
    #expect(s.players[0].bees[0] == .track(m, step: 0))
    // A Buzz die can't move a bee on a Waggle Dance track.
    #expect(engine.effects(for: .buzz, seat: 0, in: s).isEmpty)
    for i in 1...len { s = try engine.apply(.useDie(i, .advance(bee: 0)), by: 0, to: s) }
    #expect(s.players[0].claimed == [m])
    #expect(s.players[0].bees[0] == .home)
    #expect(!s.table.contains(m) && s.table.count == 3 && s.deck.count == 36)
    #expect(engine.score(s.players[0]) == engine.value(m))
}

@Test func aHiveHasOneBeePerClaimTrack() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine)
    let m = try #require(tableMeadow(engine, s, track: .buzz))
    s.players[0].bees = [.track(m, step: 1), .home]
    s = withDice(s, [.fly])
    let flies = engine.effects(for: .fly, seat: 0, in: s)
    #expect(!flies.contains(.fly(bee: 1, to: .track(m), power: nil)))
    #expect(flies.contains(.fly(bee: 1, to: .flower(m), power: nil)))
    #expect(throws: EngineError.self) {
        try engine.apply(.useDie(0, .fly(bee: 1, to: .track(m), power: nil)), by: 0, to: s)
    }
    // Another hive's bee may still join that track.
    s.players[1].bees[0] = .home
    #expect(engine.destinations(for: 0, of: s.players[1], in: s).contains(.track(m)))
}

@Test func claimingSendsEveryBeeAtThatMeadowHome() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine)
    let m = try #require(tableMeadow(engine, s, track: .buzz))
    s.players[0].bees[0] = .track(m, step: engine.length(m) - 1)
    s.players[1].bees = [.flower(m), .track(m, step: 0)]
    s.players[1].pollen = 0  // so seat 1 can't follow
    s = withDice(s, [.buzz])
    s = try engine.apply(.useDie(0, .advance(bee: 0)), by: 0, to: s)
    #expect(s.players[0].claimed == [m])
    #expect(s.players[1].bees == [.home, .home])
}

@Test func gatheringCountsBeesAtMatchingMeadowsAndNectarAtHome() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 1)
    s.table = [1, 21]          // 1 = Nectar, 21 = Pollen
    s.players[0].bees = [.flower(1), .flower(21), .home, .track(1, step: 0)]
    s.players[0].nectar = 0
    s.players[0].pollen = 0
    s = withDice(s, [.nectar, .pollen])
    s = try engine.apply(.useDie(0, .gather), by: 0, to: s)
    #expect(s.players[0].nectar == 3)   // one on the Nectar flower, one on its claim track, one at home
    s = try engine.apply(.useDie(1, .gather), by: 0, to: s)
    #expect(s.players[0].pollen == 1)
}

@Test func resourcesStopAtTheMaximum() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 1)
    s.players[0].nectar = 6
    s = withDice(s, [.nectar])
    s = try engine.apply(.useDie(0, .gather), by: 0, to: s)
    #expect(s.players[0].nectar == 7)
}

@Test func theFirstRerollIsFreeThenItCostsNectar() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine, players: 1), [.fly, .fly, .fly, .fly])
    let nectar = s.players[0].nectar
    // The first reroll of the turn is free, even with no Nectar, and only rolls the chosen dice.
    s.players[0].nectar = 0
    #expect(engine.rerollPrice(s) == 0)
    #expect(engine.isLegal(.reroll([1, 3]), in: s, for: 0))
    s = try engine.apply(.reroll([1, 3]), by: 0, to: s)
    #expect(s.players[0].nectar == 0 && s.players[0].stats.rerolls == 1)
    #expect(s.dice[0].face == .fly && s.dice[2].face == .fly)
    // After that, each reroll costs 1 Nectar.
    #expect(engine.rerollPrice(s) == 1)
    #expect(!engine.isLegal(.reroll([0]), in: s, for: 0))
    s.players[0].nectar = nectar
    s = try engine.apply(.reroll([0]), by: 0, to: s)
    #expect(s.players[0].nectar == nectar - 1 && s.players[0].stats.rerolls == 2)
}

@Test func theFreeRerollComesBackEachTurn() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 2)
    s = try engine.apply(.reroll([0]), by: 0, to: s)
    #expect(engine.rerollPrice(s) == 1)
    s = try engine.apply(.endTurn, by: 0, to: s)
    #expect(s.active == 1 && engine.rerollPrice(s) == 0)
}

@Test func gamesSavedBeforeTheFreeRerollStillLoad() throws {
    let engine = Engine(cards: cardSet)
    let s = try started(engine)
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
    json["freeRerollUsed"] = nil
    let old = try JSONDecoder().decode(GameState.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(old == s && engine.rerollPrice(old) == 0)
}

@Test func honeyPressSetsAFaceOnceATurn() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine, players: 1), [.fly, .fly, .fly, .nectar, .pollen])
    s = try engine.apply(.press(spend: [0, 1], die: 2, face: .garden), by: 0, to: s)
    #expect(s.dice.map(\.used) == [true, true, false, false, false])
    #expect(s.dice.map(\.spent) == [true, true, false, false, false])
    #expect(s.dice[2].face == .garden)
    #expect(throws: EngineError.self) { try engine.apply(.press(spend: [2, 3], die: 4, face: .fly), by: 0, to: s) }
    // A used die can't go in again.
    var t = withDice(try started(engine, players: 1), [.fly, .fly, .fly])
    t.dice[0].used = true
    #expect(!engine.isLegal(.press(spend: [0, 1], die: 2, face: .buzz), in: t, for: 0))
}

// MARK: - Hive levels

@Test func hiveLevelsAddADieOrABeeInTurn() {
    let levels = cardSet.levels
    #expect(levels.map(\.dice) == [4, 5, 5, 6, 6, 7])
    #expect(levels.map(\.bees) == [2, 2, 3, 3, 4, 4])
    #expect(levels.map(\.points) == [0, 1, 2, 3, 5, 8])
    #expect(levels.map(\.cost) == [nil, 2, 3, 4, 5, 6])
    for i in 1..<levels.count {
        let more = (levels[i].dice - levels[i - 1].dice) + (levels[i].bees - levels[i - 1].bees)
        #expect(more == 1, "\(levels[i].name)")
    }
}

@Test func growingTakesATendTheGardenDie() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine), [.garden, .fly])
    // No free Grow any more: only the Garden die offers it.
    #expect(!engine.legalActions(in: s, for: 0).contains(.grow(pay: .nectar)))
    #expect(engine.legalActions(in: s, for: 0).contains(.useDie(0, .grow(pay: .nectar))))   // 2 Nectar, cost 2
    #expect(!engine.legalActions(in: s, for: 0).contains(.useDie(0, .grow(pay: .pollen))))  // 1 Pollen
    #expect(!engine.legalActions(in: s, for: 0).contains(.useDie(1, .grow(pay: .nectar))))  // not the Fly die
}

@Test func growingAddsBeesAtOnceAndDiceFromTheNextTurn() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine), [.garden, .garden, .fly, .fly])
    for o in 1..<s.players.count { s.players[o].pollen = 0 }   // nobody follows
    // Cell: one more die, no more bees.
    s = try engine.apply(.useDie(0, .grow(pay: .nectar)), by: 0, to: s)
    #expect(s.players[0].level == 1 && s.players[0].nectar == 0)
    #expect(s.players[0].bees.count == 2)
    #expect(s.dice.count == 4)                                   // not this turn
    #expect(engine.score(s.players[0]) == 1)
    // Comb: one more bee, straight away.
    s.players[0].pollen = 3
    s = try engine.apply(.useDie(1, .grow(pay: .pollen)), by: 0, to: s)
    #expect(s.players[0].level == 2 && s.players[0].pollen == 0)
    #expect(s.players[0].bees == [.home, .home, .home])
    // Next turn's roll uses the new level.
    s = try engine.apply(.endTurn, by: 0, to: s)
    s.players[1].pollen = 0
    s = try engine.apply(.endTurn, by: 1, to: s)
    #expect(s.dice.count == 5)
}

@Test func followingAGardenDieCanGrowYourHive() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine, players: 2), [.garden])
    s.players[1].nectar = 2
    s.players[1].pollen = 1
    s = try engine.apply(.useDie(0, .grow(pay: .nectar)), by: 0, to: s)
    #expect(s.phase == .following(face: .garden, queue: [1], cost: 1))
    s = try engine.apply(.follow(.grow(pay: .nectar)), by: 1, to: s)
    #expect(s.players[1].level == 1 && s.players[1].nectar == 0 && s.players[1].pollen == 0)
}

@Test func theTopLevelCantGrowFurther() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine), [.garden])
    s.players[0].level = 5
    s.players[0].nectar = 7
    #expect(engine.growCost(0, s) == nil)
    #expect(!engine.legalActions(in: s, for: 0).contains { if case .useDie(_, .grow) = $0 { true } else { false } })
}

// MARK: - Following

@Test func othersMayPayPollenToFollowEachDie() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine, players: 3), [.nectar, .pollen])
    s.players[1].pollen = 1
    s.players[2].pollen = 0   // can't pay, so skipped
    s = try engine.apply(.useDie(0, .gather), by: 0, to: s)
    #expect(s.phase == .following(face: .nectar, queue: [1], cost: 1))
    #expect(s.decider == 1)
    #expect(throws: EngineError.notYourTurn) { try engine.apply(.endTurn, by: 0, to: s) }
    #expect(engine.legalActions(in: s, for: 1) == [.pass, .follow(.gather)])
    s = try engine.apply(.follow(.gather), by: 1, to: s)
    #expect(s.players[1].pollen == 0 && s.players[1].nectar == 4)   // 2 bees at home
    #expect(s.players[1].stats.follows == 1)
    #expect(s.followedBy == [1])
    #expect(s.phase == .playing && s.decider == 0)
}

@Test func followersWithNothingToDoAreSkipped() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine), [.dance])
    let m = try #require(tableMeadow(engine, s, track: .waggleDance))
    s.players[0].bees[0] = .track(m, step: 0)
    s = try engine.apply(.useDie(0, .advance(bee: 0)), by: 0, to: s)
    #expect(s.phase == .playing)   // seat 1 has no bee on a Waggle Dance track
}

@Test func followersWhoWouldOnlyPayAreSkipped() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine), [.pollen])
    let m = try #require(s.table.first { engine.meadow($0).res == .pollen } ?? cardSet.meadows.first { $0.res == .pollen }?.num)
    if !s.table.contains(m) { s.table[0] = m }
    s.players[0].bees[0] = .flower(m)
    // Seat 1 has Pollen to pay but no bee at a Pollen meadow: copying Dust Pollen would bring nothing.
    #expect(s.players[1].pollen >= 1 && s.players[1].bees.allSatisfy { $0 == .home })
    s = try engine.apply(.useDie(0, .gather), by: 0, to: s)
    #expect(s.phase == .playing)
}

@Test func landingOnAFlowerMayUseItsPower() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine, players: 1), [.fly, .fly])
    s.table = [2, 21, 6]   // Gain 2 Nectar; always on; uses dice
    let options = engine.effects(for: .fly, seat: 0, in: s)
    #expect(options.contains(.fly(bee: 0, to: .flower(2), power: .nothing)))
    #expect(!options.contains { if case .fly(_, .flower(21), .some) = $0 { true } else { false } })
    s = try engine.apply(.useDie(0, .fly(bee: 0, to: .flower(2), power: .nothing)), by: 0, to: s)
    #expect(s.players[0].nectar == 4)
    #expect(s.players[0].bees[0] == .flower(2))
}

// MARK: - Missions and the end

@Test func missionChecks() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 3)
    func pts(_ name: String, _ seat: Int) -> Int {
        s.players[seat].mission = missionIndex(name)
        return engine.missionPoints(for: seat, in: s)
    }
    for p in s.players.indices { s.players[p].nectar = 0; s.players[p].pollen = 0 }

    #expect(pts("Big Bouquet", 0) == 0)                 // nobody has any
    s.players[0].claimed = [5, 4]                        // Waggle Dance, Buzz
    s.players[1].claimed = [2, 31]                       // Waggle Dance, Waggle Dance
    #expect(pts("Big Bouquet", 0) == 2)                  // tied with seat 1, 3 players: tie bonus
    #expect(pts("Quiet Corner", 2) == 3)                 // nobody has fewer than 0
    #expect(pts("Quiet Corner", 0) == 0)
    #expect(pts("Perfect Balance", 0) == 3 && pts("Perfect Balance", 1) == 0 && pts("Perfect Balance", 2) == 0)
    #expect(pts("Dance Captain", 1) == 3 && pts("Dance Captain", 0) == 0)
    #expect(pts("Loudest Buzz", 0) == 3)

    s.players[1].nectar = 4; s.players[2].nectar = 4
    #expect(pts("Nectar Hoarder", 1) == 2 && pts("Nectar Hoarder", 0) == 0)
    s.players[2].pollen = 1
    #expect(pts("Pollen Packer", 2) == 3)

    #expect(pts("Royal Jelly", 0) == 0)
    s.players[0].level = 5
    #expect(pts("Royal Jelly", 0) == 2)

    #expect(pts("First Light", 1) == 0)
    s.firstToTarget = 1
    #expect(pts("First Light", 1) == 2)

    #expect(pts("Home by Dusk", 0) == 2 && pts("Busy Bees", 0) == 0)
    s.players[0].bees = [.flower(1), .track(2, step: 0)]
    #expect(pts("Home by Dusk", 0) == 0 && pts("Busy Bees", 0) == 2)

    s.players[0].nectar = 3; s.players[0].pollen = 2
    #expect(pts("Full Combs", 0) == 0)
    s.players[0].pollen = 3
    #expect(pts("Full Combs", 0) == 2)
}

@Test func aTieWithTwoPlayersGetsTheFullBonus() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 2)
    s.players[0].claimed = [1]
    s.players[1].claimed = [2]
    s.players[0].mission = missionIndex("Big Bouquet")
    #expect(engine.missionPoints(for: 0, in: s) == 3)
}

@Test func aMetMissionCountsTowardTheTarget() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 2)
    for p in s.players.indices { s.players[p].mission = nil }
    // Seat 0: 18 points on the table and Big Bouquet (+3), met with the most meadows.
    s.players[0].claimed = meadowsWorth(18, in: s)
    s.players[0].level = 0
    let table = engine.score(s.players[0])
    try #require(table < cardSet.target && table + 3 >= cardSet.target, "table score \(table)")
    s.players[0].mission = missionIndex("Big Bouquet")
    #expect(engine.targetScore(0, in: s) == table + 3)
    s = try engine.apply(.endTurn, by: 0, to: s)
    #expect(s.finalRound && s.firstToTarget == 0)
    s = try engine.apply(.endTurn, by: 1, to: s)
    let result = try #require(s.result)
    #expect(result.winners == [0] && result.scores[0] == table + 3)
}

@Test func anUnmetMissionDoesNotCount() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 2)
    s.players[0].claimed = meadowsWorth(18, in: s)
    s.players[0].level = 0
    s.players[0].mission = missionIndex("Quiet Corner")    // seat 0 has the most meadows: not met
    s.players[1].mission = nil
    #expect(engine.targetScore(0, in: s) == engine.score(s.players[0]))
    s = try engine.apply(.endTurn, by: 0, to: s)
    #expect(!s.finalRound)
}

@Test func reachingTheTargetFinishesTheRound() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 3)
    for p in s.players.indices { s.players[p].pollen = 0; s.players[p].mission = nil }
    // Seat 1 is one step from a meadow that takes it past the target.
    let m = try #require(tableMeadow(engine, s, track: .buzz))
    s.players[1].level = 0
    s.players[1].claimed = meadowsWorth(cardSet.target - engine.value(m), in: s)
    s.players[1].bees[0] = .track(m, step: engine.length(m) - 1)
    s = try engine.apply(.endTurn, by: 0, to: s)
    #expect(s.firstToTarget == nil)
    s = withDice(s, [.buzz])
    s = try engine.apply(.useDie(0, .advance(bee: 0)), by: 1, to: s)
    #expect(engine.score(s.players[1]) >= cardSet.target)
    #expect(s.finalRound && !s.isOver && s.firstToTarget == 1)
    s = try engine.apply(.endTurn, by: 1, to: s)
    #expect(s.active == 2 && !s.isOver)       // seat 2 still gets their turn
    s = try engine.apply(.endTurn, by: 2, to: s)
    #expect(s.isOver)
    let result = try #require(s.result)
    #expect(result.winners == [1])
    #expect(engine.legalActions(in: s, for: 0).isEmpty)
}

@Test func missionPointsAreAddedAtTheEnd() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine)
    s.finalRound = true
    s.players[0].mission = missionIndex("Home by Dusk")
    s.players[1].mission = missionIndex("Busy Bees")
    s = try engine.apply(.endTurn, by: 0, to: s)
    s.players[1].pollen = 0
    s = try engine.apply(.endTurn, by: 1, to: s)
    let result = try #require(s.result)
    #expect(result.missionPoints == [2, 0] && result.missionsMet == [true, false])
    #expect(result.scores == [2, 0] && result.winners == [0])
}

@Test func tiesGoToMostMeadowsThenMostLeftOver() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine)
    s.finalRound = true
    s.players[0].mission = nil
    s.players[1].mission = nil
    let five = cardSet.meadows.first { $0.points == 5 }!.num
    let two = cardSet.meadows.first { $0.points == 2 }!.num
    let three = cardSet.meadows.first { $0.points == 3 }!.num
    s.players[0].claimed = [five]
    s.players[1].claimed = [two, three]
    s = try engine.apply(.endTurn, by: 0, to: s)
    s.players[1].pollen = 0
    s = try engine.apply(.endTurn, by: 1, to: s)
    let result = try #require(s.result)
    #expect(result.scores == [5, 5])
    #expect(result.winners == [1] && result.wonOnTiebreak)
}

@Test func stateSurvivesSavingAndLoading() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 3)
    s = try engine.apply(.reroll([0]), by: 0, to: s)
    s.players[0].claimed = [12]
    s = withDice(s, [.garden, .nectar])
    s = try engine.apply(.useDie(0, .usePower(meadow: 12, .action(.nectar, .gather))), by: 0, to: s)
    let data = try JSONEncoder().encode(s)
    #expect(try JSONDecoder().decode(GameState.self, from: data) == s)
}

// MARK: - Random games

/// Meadows whose power an action uses (including powers inside powers).
func powersUsed(by action: Action) -> [Int] {
    func inTarget(_ t: PowerTarget) -> [Int] {
        switch t {
        case .reuse(_, let e), .action(_, let e): inEffect(e)
        case .borrow(_, let m, let t), .table(let m, let t): [m] + inTarget(t)
        default: []
        }
    }
    func inEffect(_ e: Effect) -> [Int] {
        switch e {
        case .fly(_, .flower(let m), .some(let t)): [m] + inTarget(t)
        case .usePower(let m, let t): [m] + inTarget(t)
        default: []
        }
    }
    switch action {
    case .useDie(_, let e), .follow(let e): return inEffect(e)
    default: return []
    }
}

/// Plays a whole game choosing legal actions at random (from a separate seeded generator),
/// checking the state after every move. Returns the final state; `used` collects the powers used,
/// always-on ones included.
@discardableResult
/// Runs `body` for each seed on every core (as child tasks, so `#expect` inside still counts)
/// and gives back the results in seed order.
func inParallel<T: Sendable>(_ seeds: some Sequence<UInt64>, _ body: @escaping @Sendable (UInt64) -> T) async -> [T] {
    await withTaskGroup(of: (Int, T).self) { group in
        for (i, seed) in seeds.enumerated() { group.addTask { (i, body(seed)) } }
        var out: [(Int, T)] = []
        for await r in group { out.append(r) }
        return out.sorted { $0.0 < $1.0 }.map(\.1)
    }
}

func playRandomGame(_ engine: Engine, players: Int, seed: UInt64, check: Bool = false, watches: Bool = false,
                     used: UnsafeMutablePointer<Set<Int>>? = nil) -> GameState {
    var s = engine.newGame(hives: Array(hiveIDs.prefix(players)), seed: seed, watches: watches)
    var chooser = SeededRandom(seed: seed &* 31 &+ 5)
    var moves = 0
    while let seat = s.decider {
        moves += 1
        precondition(moves < 100_000, "game \(seed) with \(players) players is stuck")
        let action = randomAction(engine, s, seat, &chooser)
        if let used {
            used.pointee.formUnion(powersUsed(by: action))
            if case .following(_, _, 2) = s.phase, case .follow = action { used.pointee.insert(21) }
            let grows: Bool = switch action {
            case .useDie(_, .grow), .follow(.grow): true
            default: false
            }
            if grows, let cost = engine.growCost(seat, s), cost < engine.cards.levels[s.players[seat].level + 1].cost! {
                used.pointee.insert(10)
            }
        }
        do {
            s = try engine.apply(action, by: seat, to: s)
        } catch {
            Issue.record("seed \(seed): legal action \(action) threw \(error)")
            return s
        }
        if check { checkInvariants(engine, s, seed: seed) }
        // Watch games: now and then someone not on turn changes their watch.
        if s.usesWatches, !s.isOver, chooser.int(below: 6) == 0 {
            let who = chooser.int(below: s.players.count)
            let changes = engine.watchActions(for: who, in: s)
            if !changes.isEmpty { s = try! engine.apply(changes[chooser.int(below: changes.count)], by: who, to: s) }
        }
    }
    return s
}

/// Picks a kind of action first, so the hundreds of reroll and press variations don't crowd out the rest,
/// and prefers climbing tracks and using meadow powers when it can. Ends the turn rarely while dice are left.
func randomAction(_ engine: Engine, _ s: GameState, _ seat: Int, _ rng: inout SeededRandom) -> Action {
    let all = engine.legalActions(in: s, for: seat)
    precondition(!all.isEmpty, "no legal action for the deciding player")
    func kind(_ a: Action) -> Int {
        if !powersUsed(by: a).isEmpty { return 8 }
        switch a {
        case .keepMission: return 0
        case .useDie: return 1
        case .reroll: return 2
        case .press: return 3
        case .grow: return 4
        case .endTurn: return 5
        case .follow: return 6
        case .pass: return 7
        case .rerollWasp: return 9
        case .letWaspGo: return 10
        case .watches: return 11
        }
    }
    // Climb a track a third of the time when possible, or aimless play takes thousands of turns.
    let climbs = all.filter { if case .useDie(_, .advance) = $0 { true } else if case .follow(.advance) = $0 { true } else { false } }
    if !climbs.isEmpty, rng.int(below: 3) == 0 { return climbs[rng.int(below: climbs.count)] }
    var groups = Dictionary(grouping: all, by: kind)
    if let powers = groups[8], rng.int(below: 2) == 0 {
        // Pick a meadow first, so powers with many choices don't crowd out the rest.
        let byMeadow = Dictionary(grouping: powers) { powersUsed(by: $0).last! }
        let keys = byMeadow.keys.sorted()
        let pick = byMeadow[keys[rng.int(below: keys.count)]]!
        return pick[rng.int(below: pick.count)]
    }
    if groups.count > 1, rng.int(below: 10) > 0 { groups[5] = nil }       // end turn less often
    if groups.keys.contains(where: { $0 != 2 && $0 != 3 }), rng.int(below: 4) > 0 { groups[2] = nil; groups[3] = nil }
    let keys = groups.keys.sorted()
    let group = groups[keys[rng.int(below: keys.count)]]!
    return group[rng.int(below: group.count)]
}

func checkInvariants(_ engine: Engine, _ s: GameState, seed: UInt64) {
    let cards = engine.cards
    let claimed = s.players.flatMap(\.claimed)
    let everywhere = s.table + s.deck + claimed
    #expect(everywhere.count == 40 && Set(everywhere).count == 40, "seed \(seed): meadows lost or doubled")
    for p in s.players {
        let cap = engine.maxResource(of: p)
        #expect((0...cap).contains(p.nectar) && (0...cap).contains(p.pollen), "seed \(seed)")
        if p.isNest {
            #expect(p.bees.count == cards.paperNest.wasps, "seed \(seed)")
            #expect(!p.bees.contains { if case .flower = $0 { true } else { false } }, "seed \(seed): a wasp on a flower")
            #expect(Set(p.bees.compactMap(\.meadow)).count == p.bees.compactMap(\.meadow).count, "seed \(seed): two wasps on one meadow")
            #expect(p.level < cards.paperNest.strengths[p.nestStrength!].levels.count, "seed \(seed)")
            #expect(p.mission == nil, "seed \(seed)")
        } else {
            #expect(p.bees.count == cards.levels[p.level].bees, "seed \(seed)")
            let flowers = p.bees.compactMap { if case .flower(let m) = $0 { m } else { nil } }
            #expect(Set(flowers).count == flowers.count, "seed \(seed): two of a hive's bees on one flower")
        }
        for spot in p.bees {
            if let m = spot.meadow { #expect(s.table.contains(m), "seed \(seed): bee at a meadow not on the table") }
            if case .track(let m, let step) = spot { #expect(step >= 0 && step < engine.length(m), "seed \(seed)") }
        }
    }
    // Growing mid-turn adds dice only from the next turn, so this turn can have fewer.
    if s.phase == .playing, !s.players[s.active].isNest {
        #expect(s.dice.count <= min(cards.levels[s.players[s.active].level].dice, cards.diceTotal))
    }
    if s.isOver { #expect(s.result.map { !$0.winners.isEmpty } == true) }
}

@Test(arguments: 1...5)
func randomGamesAlwaysFinishWithAWinner(players: Int) async {
    let engine = Engine(cards: cardSet)
    let games = await inParallel(TestDepth.seeds(400)) { seed in
        playRandomGame(engine, players: players, seed: seed &+ UInt64(players) * 10_000, check: seed <= 60)
    }
    for (seed, s) in zip(TestDepth.seeds(400), games) {
        guard let result = s.result else { Issue.record("seed \(seed) never ended"); return }
        #expect(!result.winners.isEmpty)
        #expect(result.scores.indices.contains(result.winners[0]))
        let reachedTarget = s.firstToTarget != nil   // a met mission can count, then stop being met
        #expect(reachedTarget || (s.table.isEmpty && s.deck.isEmpty), "seed \(seed) ended early")
    }
}

@Test(.fullRunOnly) func randomGamesUseEveryPower() async {
    let engine = Engine(cards: cardSet)
    let perGame = await inParallel(UInt64(1)...200) { seed in
        var used = Set<Int>()
        playRandomGame(engine, players: 2 + Int(seed % 4), seed: seed &+ 50_000, used: &used)
        return used
    }
    let used = perGame.reduce(into: Set<Int>()) { $0.formUnion($1) }
    #expect(used == Set(1...40), "never used: \(Set(1...40).subtracting(used).sorted())")
}

/// Prints how long random games run, for a feel of the pacing (not a rule check).
@Test(.fullRunOnly) func randomGameLengths() async {
    let engine = Engine(cards: cardSet)
    for players in 1...5 {
        let games = await inParallel(UInt64(1)...40) { playRandomGame(engine, players: players, seed: $0 &+ 99_000) }
        let rounds = games.map { Double($0.turn) / Double(players) }
        let avg = rounds.reduce(0, +) / Double(rounds.count)
        print("\(players) players: \(String(format: "%.1f", avg)) rounds on average, longest \(Int(rounds.max()!))")
    }
}


@Test func aHiveHasAtMostOneBeeOnEachFlower() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine, players: 2), [.fly])
    let m = s.table[0]
    s.players[0].bees[0] = .flower(m)
    let flights = engine.legalActions(in: s, for: 0).compactMap { a -> Destination? in
        if case .useDie(_, .fly(let b, let to, _)) = a, b != 0 { return to } else { return nil }
    }
    // The hive's other bees can't land where one of its bees already is, but can go elsewhere.
    #expect(!flights.contains(.flower(m)))
    #expect(flights.contains(.flower(s.table[1])))
    // Another hive's bee on that flower doesn't stop it.
    var t = s
    t.players[0].bees[0] = .home
    t.players[1].bees[0] = .flower(m)
    let open = engine.legalActions(in: t, for: 0).contains { a in
        if case .useDie(_, .fly(_, .flower(m), _)) = a { true } else { false }
    }
    #expect(open)
}

@Test func aFlyingBeeMustChangeMeadows() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine, players: 2), [.fly])
    let (m, other) = (s.table[0], s.table[1])
    // From a flower: not up onto that meadow's track, but any other meadow, or home.
    s.players[0].bees = [.flower(m), .home]
    let fromFlower = engine.destinations(for: 0, of: s.players[0], in: s)
    #expect(!fromFlower.contains(.track(m)))
    #expect(!fromFlower.contains(.flower(m)))
    #expect(fromFlower.contains(.track(other)))
    #expect(fromFlower.contains(.flower(other)))
    #expect(fromFlower.contains(.home))
    #expect(throws: EngineError.self) {
        try engine.apply(.useDie(0, .fly(bee: 0, to: .track(m), power: nil)), by: 0, to: s)
    }
    // The bee at home may still join that track.
    #expect(engine.destinations(for: 1, of: s.players[0], in: s).contains(.track(m)))
    // From a track: not down onto that meadow's flower.
    s.players[0].bees = [.track(m, step: 1), .home]
    let fromTrack = engine.destinations(for: 0, of: s.players[0], in: s)
    #expect(!fromTrack.contains(.flower(m)))
    #expect(fromTrack.contains(.flower(other)))
    #expect(fromTrack.contains(.track(other)))
}
