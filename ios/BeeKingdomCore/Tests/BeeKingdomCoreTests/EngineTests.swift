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
    s.dice = faces.map { Die(face: $0, used: false) }
    return s
}

/// A meadow on the table whose track is this kind.
func tableMeadow(_ engine: Engine, _ s: GameState, track: ClaimTrack) -> Int? {
    s.table.first { engine.meadow($0).track == track }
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
    let len = engine.meadow(m).length
    s = withDice(s, [.fly] + Array(repeating: .dance, count: len))
    s = try engine.apply(.useDie(0, .fly(bee: 0, to: .track(m), power: nil)), by: 0, to: s)
    #expect(s.players[0].bees[0] == .track(m, step: 0))
    // A Buzz die can't move a bee on a Waggle Dance track.
    #expect(engine.effects(for: .buzz, seat: 0, in: s).isEmpty)
    for i in 1...len { s = try engine.apply(.useDie(i, .advance(bee: 0)), by: 0, to: s) }
    #expect(s.players[0].claimed == [m])
    #expect(s.players[0].bees[0] == .home)
    #expect(!s.table.contains(m) && s.table.count == 3 && s.deck.count == 36)
    #expect(engine.score(s.players[0]) == engine.meadow(m).value)
}

@Test func claimingSendsEveryBeeAtThatMeadowHome() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine)
    let m = try #require(tableMeadow(engine, s, track: .buzz))
    s.players[0].bees[0] = .track(m, step: engine.meadow(m).length - 1)
    s.players[1].bees = [.flower(m), .track(m, step: 0)]
    s.players[1].pollen = 0  // so seat 1 can't follow
    s = withDice(s, [.buzz])
    s = try engine.apply(.useDie(0, .advance(bee: 0)), by: 0, to: s)
    #expect(s.players[0].claimed == [m])
    #expect(s.players[1].bees == [.home, .home])
}

@Test func gatheringCountsBeesOnMatchingFlowersAndNectarAtHome() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 1)
    s.table = [1, 21]          // 1 = Nectar, 21 = Pollen
    s.players[0].bees = [.flower(1), .flower(21), .home, .track(1, step: 0)]
    s.players[0].nectar = 0
    s.players[0].pollen = 0
    s = withDice(s, [.nectar, .pollen])
    s = try engine.apply(.useDie(0, .gather), by: 0, to: s)
    #expect(s.players[0].nectar == 2)   // one on the Nectar flower, one at home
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

@Test func rerollCostsNectarAndOnlyRollsTheChosenDice() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine, players: 1), [.fly, .fly, .fly, .fly])
    s = try engine.apply(.reroll([1, 3]), by: 0, to: s)
    #expect(s.players[0].nectar == 1 && s.players[0].stats.rerolls == 1)
    #expect(s.dice[0].face == .fly && s.dice[2].face == .fly)
    s.players[0].nectar = 0
    #expect(!engine.isLegal(.reroll([0]), in: s, for: 0))
}

@Test func honeyPressSetsAFaceOnceATurn() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine, players: 1), [.fly, .fly, .fly, .nectar, .pollen])
    s = try engine.apply(.press(spend: [0, 1], die: 2, face: .garden), by: 0, to: s)
    #expect(s.dice.map(\.used) == [true, true, false, false, false])
    #expect(s.dice[2].face == .garden)
    #expect(throws: EngineError.self) { try engine.apply(.press(spend: [2, 3], die: 4, face: .fly), by: 0, to: s) }
    // A used die can't go in again.
    var t = withDice(try started(engine, players: 1), [.fly, .fly, .fly])
    t.dice[0].used = true
    #expect(!engine.isLegal(.press(spend: [0, 1], die: 2, face: .buzz), in: t, for: 0))
}

@Test func growingCostsOneResourceAndAddsBeesDiceAndPoints() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine)
    #expect(engine.legalActions(in: s, for: 0).contains(.grow(pay: .nectar)))   // 2 Nectar, cost 2
    #expect(!engine.legalActions(in: s, for: 0).contains(.grow(pay: .pollen)))  // 1 Pollen
    s = try engine.apply(.grow(pay: .nectar), by: 0, to: s)
    #expect(s.players[0].level == 1 && s.players[0].nectar == 0)
    #expect(s.players[0].bees.count == cardSet.levels[1].bees)
    #expect(engine.score(s.players[0]) == cardSet.levels[1].points)
    // More dice from the next turn.
    s.players[0].level = 2
    s = try engine.apply(.endTurn, by: 0, to: s)
    s.players[1].pollen = 0
    s = try engine.apply(.endTurn, by: 1, to: s)
    #expect(s.dice.count == cardSet.levels[2].dice)
}

// MARK: - Following

@Test func othersMayPayPollenToFollowEachDie() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try started(engine, players: 3), [.nectar, .pollen])
    s.players[1].pollen = 1
    s.players[2].pollen = 0   // can't pay, so skipped
    s = try engine.apply(.useDie(0, .gather), by: 0, to: s)
    #expect(s.phase == .following(face: .nectar, queue: [1]))
    #expect(s.decider == 1)
    #expect(throws: EngineError.notYourTurn) { try engine.apply(.endTurn, by: 0, to: s) }
    #expect(engine.legalActions(in: s, for: 1) == [.pass, .follow(.gather)])
    s = try engine.apply(.follow(.gather), by: 1, to: s)
    #expect(s.players[1].pollen == 0 && s.players[1].nectar == 4)   // 2 bees at home
    #expect(s.players[1].stats.follows == 1)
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

// MARK: - Powers

@Test func powerCodesParse() {
    #expect(Power(code: "nectar+2") == .gain(.nectar, 2))
    #expect(Power(code: "Pollen+1") == .gain(.pollen, 1))
    #expect(Power(code: "dance") == .advance(.waggleDance))
    #expect(Power(code: "advance") == .advance(nil))
    #expect(Power(code: "fly") == .fly)
    #expect(Power(code: nil) == nil)
    #expect(Power(code: "something odd") == nil)
}

@Test func tendTheGardenUsesAClaimedMeadowsPower() throws {
    let engine = Engine(cards: cardSet, powers: [5: .gain(.pollen, 2)])
    var s = withDice(try started(engine, players: 1), [.garden])
    #expect(engine.effects(for: .garden, seat: 0, in: s).isEmpty)
    s.players[0].claimed = [5]
    s = try engine.apply(.useDie(0, .usePower(meadow: 5, .nothing)), by: 0, to: s)
    #expect(s.players[0].pollen == 3)
}

@Test func landingOnAFlowerMayUseItsPower() throws {
    let engine = Engine(cards: cardSet, powers: [1: .gain(.nectar, 3)])
    var s = withDice(try started(engine, players: 1), [.fly, .fly])
    s.table = [1, 2, 3]
    let options = engine.effects(for: .fly, seat: 0, in: s)
    #expect(options.contains(.fly(bee: 0, to: .flower(1), power: .nothing)))
    #expect(!options.contains(.fly(bee: 0, to: .flower(2), power: .nothing)))
    s = try engine.apply(.useDie(0, .fly(bee: 0, to: .flower(1), power: .nothing)), by: 0, to: s)
    #expect(s.players[0].nectar == 5)
}

// MARK: - Missions and the end

@Test func everyMissionCanBeChecked() throws {
    let names = Set(cardSet.meadows.map(\.name))
    for m in cardSet.missions where m.goal.hasPrefix("Claim ") && m.name != "Big Bouquet" {
        let (need, list) = try #require(Engine.claimList(m.goal), "\(m.name)")
        #expect(need == 2)
        #expect(list.isSubset(of: names), "\(m.name): \(list.subtracting(names))")
    }
}

@Test func missionChecks() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine)
    func met(_ name: String, _ seat: Int) -> Bool {
        engine.missionMet(cardSet.missions.firstIndex { $0.name == name }!, by: seat, in: s)
    }
    #expect(!met("Big Bouquet", 0))           // nobody has any
    s.players[0].claimed = [25, 35]           // Crocus Hollow, Snowdrop Glade
    s.players[1].claimed = [1]
    #expect(met("Spring Fling", 0) && !met("Spring Fling", 1))
    #expect(met("Big Bouquet", 0) && !met("Big Bouquet", 1))
    #expect(met("Pollen Packer", 0) && met("Nectar Hoarder", 1))
    #expect(!met("Royal Jelly", 0) && !met("Royal Jelly", 1))  // everyone on the first level: no one
    s.players[1].level = 2
    #expect(met("Royal Jelly", 1) && !met("Royal Jelly", 0))
    #expect(!met("Busy Bees", 0))
    s.players[0].bees = [.flower(1), .track(2, step: 0)]
    #expect(met("Busy Bees", 0))
    s.players[0].nectar = 5; s.players[0].pollen = 5
    #expect(met("Full Combs", 0))
}

@Test func reachingTheTargetFinishesTheRound() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 3)
    for p in s.players.indices { s.players[p].pollen = 0 }
    // Seat 1 is one step from a meadow that takes it past the target.
    let m = try #require(tableMeadow(engine, s, track: .buzz))
    s.players[1].claimed = cardSet.meadows.filter { !s.table.contains($0.num) && !s.deck.isEmpty }.prefix(8).map(\.num)
    s.players[1].bees[0] = .track(m, step: engine.meadow(m).length - 1)
    s = try engine.apply(.endTurn, by: 0, to: s)
    s = withDice(s, [.buzz])
    s = try engine.apply(.useDie(0, .advance(bee: 0)), by: 1, to: s)
    #expect(engine.score(s.players[1]) >= cardSet.target)
    #expect(s.finalRound && !s.isOver)
    s = try engine.apply(.endTurn, by: 1, to: s)
    #expect(s.active == 2 && !s.isOver)       // seat 2 still gets their turn
    s = try engine.apply(.endTurn, by: 2, to: s)
    #expect(s.isOver)
    let result = try #require(s.result)
    #expect(result.winners == [1])
    #expect(engine.legalActions(in: s, for: 0).isEmpty)
}

@Test func tiesGoToMostMeadowsThenMostLeftOver() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine)
    s.finalRound = true
    s.players[0].mission = nil
    s.players[1].mission = nil
    let a = cardSet.meadows.first { $0.value == 4 }!.num
    let b = cardSet.meadows.filter { $0.value == 2 }.prefix(2).map(\.num)
    s.players[0].claimed = [a]
    s.players[1].claimed = b
    s = try engine.apply(.endTurn, by: 0, to: s)
    s.players[1].pollen = 0
    s = try engine.apply(.endTurn, by: 1, to: s)
    let result = try #require(s.result)
    #expect(result.scores == [4, 4])
    #expect(result.winners == [1] && result.wonOnTiebreak)
}

@Test func stateSurvivesSavingAndLoading() throws {
    let engine = Engine(cards: cardSet)
    var s = try started(engine, players: 3)
    s = try engine.apply(.reroll([0]), by: 0, to: s)
    let data = try JSONEncoder().encode(s)
    #expect(try JSONDecoder().decode(GameState.self, from: data) == s)
}

// MARK: - Random games

/// Plays a whole game choosing legal actions at random (from a separate seeded generator),
/// checking the state after every move. Returns the final state.
@discardableResult
func playRandomGame(_ engine: Engine, players: Int, seed: UInt64, check: Bool = false) -> GameState {
    var s = engine.newGame(hives: Array(hiveIDs.prefix(players)), seed: seed)
    var chooser = SeededRandom(seed: seed &* 31 &+ 5)
    var moves = 0
    while let seat = s.decider {
        moves += 1
        precondition(moves < 20_000, "game \(seed) with \(players) players is stuck")
        let action = randomAction(engine, s, seat, &chooser)
        do {
            s = try engine.apply(action, by: seat, to: s)
        } catch {
            Issue.record("seed \(seed): legal action \(action) threw \(error)")
            return s
        }
        if check { checkInvariants(engine, s, seed: seed) }
    }
    return s
}

/// Picks a kind of action first, so the hundreds of reroll and press variations don't crowd out the rest.
/// Ends the turn rarely while dice are left, so games move along.
func randomAction(_ engine: Engine, _ s: GameState, _ seat: Int, _ rng: inout SeededRandom) -> Action {
    let all = engine.legalActions(in: s, for: seat)
    precondition(!all.isEmpty, "no legal action for the deciding player")
    func kind(_ a: Action) -> Int {
        switch a {
        case .keepMission: 0
        case .useDie: 1
        case .reroll: 2
        case .press: 3
        case .grow: 4
        case .endTurn: 5
        case .follow: 6
        case .pass: 7
        }
    }
    var groups = Dictionary(grouping: all, by: kind)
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
        #expect((0...cards.maxResource).contains(p.nectar) && (0...cards.maxResource).contains(p.pollen), "seed \(seed)")
        #expect(p.bees.count == cards.levels[p.level].bees, "seed \(seed)")
        for spot in p.bees {
            if let m = spot.meadow { #expect(s.table.contains(m), "seed \(seed): bee at a meadow not on the table") }
            if case .track(let m, let step) = spot { #expect(step < engine.meadow(m).length, "seed \(seed)") }
        }
    }
    // Growing mid-turn adds dice only from the next turn, so this turn can have fewer.
    if s.phase == .playing { #expect(s.dice.count <= min(cards.levels[s.players[s.active].level].dice, cards.diceTotal)) }
    if s.isOver { #expect(s.result.map { !$0.winners.isEmpty } == true) }
}

@Test(arguments: 1...5)
func randomGamesAlwaysFinishWithAWinner(players: Int) {
    let engine = Engine(cards: cardSet, powers: samplePowers)
    for seed in UInt64(1)...400 {
        let s = playRandomGame(engine, players: players, seed: seed &+ UInt64(players) * 10_000, check: seed <= 60)
        guard let result = s.result else { Issue.record("seed \(seed) never ended"); return }
        #expect(!result.winners.isEmpty)
        #expect(result.scores.indices.contains(result.winners[0]))
        let reachedTarget = s.players.contains { engine.score($0) >= engine.cards.target }
        #expect(reachedTarget || (s.table.isEmpty && s.deck.isEmpty), "seed \(seed) ended early")
    }
}

/// Stand-in powers so random games exercise Tend the Garden and landing powers.
let samplePowers: [Int: Power] = {
    var out: [Int: Power] = [:]
    let kinds: [Power] = [.gain(.nectar, 2), .gain(.pollen, 1), .advance(.waggleDance), .advance(.buzz), .advance(nil), .fly]
    for n in 1...40 { out[n] = kinds[n % kinds.count] }
    return out
}()

/// Prints how long random games run, for a feel of the pacing (not a rule check).
@Test func randomGameLengths() {
    let engine = Engine(cards: cardSet, powers: samplePowers)
    for players in 1...5 {
        let games = (UInt64(1)...40).map { playRandomGame(engine, players: players, seed: $0 &+ 99_000) }
        let rounds = games.map { Double($0.turn) / Double(players) }
        let avg = rounds.reduce(0, +) / Double(rounds.count)
        print("\(players) players: \(String(format: "%.1f", avg)) rounds on average, longest \(Int(rounds.max()!))")
    }
}
