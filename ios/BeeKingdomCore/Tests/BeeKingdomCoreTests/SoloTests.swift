import Foundation
import Testing
@testable import BeeKingdomCore

// The solo game against the Paper Nest: a test for each wasp rule (bees/PLAN.md, Phase 3),
// then random solo games.

private let nest = 1
private let you = 0

/// A solo game past the mission pick, on your first turn.
private func soloStarted(_ engine: Engine, strength: Int = 0, seed: UInt64 = 1) throws -> GameState {
    let s = engine.newSoloGame(hive: "amber", strength: strength, seed: seed)
    return try engine.apply(.keepMission(0), by: you, to: s)
}

/// The same game, switched to the start of the nest's turn without running it.
private func nestsTurn(_ s: GameState) -> GameState {
    var s = s
    s.active = nest
    s.dice = []
    s.followedBy = []
    s.solo?.log = []
    s.phase = .playing
    return s
}

private func waspTrack(_ s: GameState, _ w: Int) -> (meadow: Int, step: Int)? {
    if case .track(let m, let step) = s.players[nest].bees[w] { return (m, step) }
    return nil
}

// MARK: - Setup and turns

@Test func soloSetupHasTheNestAsSecondSeat() {
    let engine = Engine(cards: cardSet)
    let s = engine.newSoloGame(hive: "amber", strength: 2, seed: 3)
    #expect(s.players.count == 2)
    #expect(s.solo == Solo(player: 0, nest: 1, log: []))
    let n = s.players[nest]
    #expect(n.isNest && n.nestStrength == 2 && n.hive == Engine.nestHive)
    #expect(n.nectar == 0 && n.pollen == 0 && n.level == 0)
    #expect(n.bees == Array(repeating: .home, count: cardSet.paperNest.wasps))
    #expect(n.missionChoices.isEmpty && n.mission == nil)
    #expect(s.players[you].missionChoices.count == 2)
    #expect(s.table.count == 4, "set up like a two-player game")
    #expect(s.decider == you)
}

@Test func onlyYouPickAMissionThenYouGoFirst() throws {
    let engine = Engine(cards: cardSet)
    let s = try soloStarted(engine)
    #expect(s.phase == .playing && s.active == you && s.decider == you)
    #expect(s.dice.count == cardSet.levels[0].dice)
    #expect(engine.legalActions(in: s, for: nest).isEmpty)
}

@Test func theNestNeverFollowsYou() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try soloStarted(engine), [.nectar, .fly])
    s = try engine.apply(.useDie(0, .gather), by: you, to: s)
    #expect(s.phase == .playing && s.decider == you)
}

@Test func endingYourTurnPlaysTheNestsTurnAndComesBack() throws {
    let engine = Engine(cards: cardSet)
    // Leave yourself nothing to spend, so the nest's turn never waits on you.
    var s = try soloStarted(engine, seed: 11)
    s.players[you].nectar = 0
    s.players[you].pollen = 0
    s = try engine.apply(.endTurn, by: you, to: s)
    #expect(s.active == you && s.phase == .playing && s.turn == 3)
    let log = s.solo!.log
    let rolled = log.filter { if case .rolled = $0 { true } else { false } }.count
    #expect(rolled == cardSet.paperNest.strengths[0].levels[0].dice)
    // Every die rolled either acted or was put aside.
    let settled = log.filter { if case .acted = $0 { true } else if case .discarded = $0 { true } else { false } }.count
    #expect(settled == rolled)
}

@Test func sameSeedSameSoloGame() {
    let engine = Engine(cards: cardSet)
    let a = playRandomSolo(engine, strength: 1, seed: 42)
    let b = playRandomSolo(engine, strength: 1, seed: 42)
    #expect(a == b)
}

// MARK: - What each wasp die does

@Test func aWaspFliesToTheFirstMeadowWithoutAWasp() throws {
    let engine = Engine(cards: cardSet)
    var s = nestsTurn(try soloStarted(engine))
    engine.waspAct(.fly, &s)
    #expect(waspTrack(s, 0)! == (s.table[0], 0))
    engine.waspAct(.fly, &s)
    #expect(waspTrack(s, 1)! == (s.table[1], 0))
    #expect(s.solo!.log == [.flew(wasp: 0, meadow: s.table[0]), .flew(wasp: 1, meadow: s.table[1])])
}

@Test func waspsNeverLandOnFlowersOrShareAMeadow() throws {
    let engine = Engine(cards: cardSet)
    var s = nestsTurn(try soloStarted(engine))
    for _ in 0..<6 { engine.waspAct(.fly, &s) }
    let meadows = s.players[nest].bees.compactMap(\.meadow)
    #expect(meadows.count == 4 && Set(meadows).count == 4)
    #expect(!engine.waspCanUse(.fly, s), "no wasp left at the nest")
}

@Test func theNestGathersBothResourcesForWaspsAtTheNest() throws {
    let engine = Engine(cards: cardSet)
    var s = nestsTurn(try soloStarted(engine))
    engine.waspAct(.fly, &s)                    // 3 wasps left at the nest
    engine.waspAct(.nectar, &s)
    engine.waspAct(.pollen, &s)
    #expect(s.players[nest].nectar == 3 && s.players[nest].pollen == 3)
    engine.waspAct(.nectar, &s)
    engine.waspAct(.nectar, &s)
    #expect(s.players[nest].nectar == cardSet.paperNest.strengths[0].store, "stops at the nest's store")
    #expect(!engine.waspCanUse(.nectar, s), "a full store can't gather")
}

@Test func gatheringWithEveryWaspOutDoesNothing() throws {
    let engine = Engine(cards: cardSet)
    var s = nestsTurn(try soloStarted(engine))
    for _ in 0..<4 { engine.waspAct(.fly, &s) }
    #expect(!engine.waspCanUse(.nectar, s) && !engine.waspCanUse(.pollen, s))
}

@Test func danceAndBuzzMoveEveryWaspOnThatKindOfTrack() throws {
    let engine = Engine(cards: cardSet)
    var s = nestsTurn(try soloStarted(engine))
    for _ in 0..<4 { engine.waspAct(.fly, &s) }
    let before = s.players[nest].bees
    #expect(engine.waspCanUse(.dance, s) == s.table.contains { engine.meadow($0).track == .waggleDance })
    engine.waspAct(.dance, &s)
    for w in before.indices {
        guard case .track(let m, let step) = before[w] else { continue }
        let moved = engine.meadow(m).track == .waggleDance
        if moved && engine.length(m) == 1 {
            #expect(s.players[nest].claimed.contains(m))
        } else {
            #expect(s.players[nest].bees[w] == .track(m, step: moved ? step + 1 : step))
        }
    }
}

@Test func aWaspClimbingOffTheTopClaimsTheMeadowForTheNest() throws {
    let engine = Engine(cards: cardSet)
    var s = nestsTurn(try soloStarted(engine))
    let m = s.table[0]
    let track = engine.meadow(m).track
    s.players[nest].bees[0] = .track(m, step: engine.length(m) - 1)
    s.players[you].bees[0] = .flower(m)
    let deckBefore = s.deck.count
    engine.waspAct(track == .waggleDance ? .dance : .buzz, &s)
    #expect(s.players[nest].claimed == [m])
    #expect(s.players[nest].bees[0] == .home && s.players[you].bees[0] == .home, "everyone at the meadow goes home")
    #expect(!s.table.contains(m) && s.table.count == 4 && s.deck.count == deckBefore - 1)
    #expect(s.solo!.log.last == .claimed(meadow: m))
    #expect(engine.score(s.players[nest]) == engine.value(m))
}

@Test func yourClaimSendsTheWaspsThereHome() throws {
    let engine = Engine(cards: cardSet)
    var s = try soloStarted(engine)
    let m = s.table[0]
    s.players[nest].bees[0] = .track(m, step: 0)
    s.players[you].bees[0] = .track(m, step: engine.length(m) - 1)
    s = withDice(s, [engine.meadow(m).track == .waggleDance ? .dance : .buzz])
    s = try engine.apply(.useDie(0, .advance(bee: 0)), by: you, to: s)
    #expect(s.players[you].claimed == [m] && s.players[nest].bees[0] == .home)
}

// MARK: - Raids (the nest's Tend the Garden)

private func raid(_ json: String) -> Raid { try! JSONDecoder().decode(Raid.self, from: Data(json.utf8)) }

@Test func raidsTakeFromYouOrFeedTheNest() throws {
    let engine = Engine(cards: cardSet)
    var s = nestsTurn(try soloStarted(engine))
    s.players[you].nectar = 3
    s.players[you].pollen = 0

    engine.doRaid(raid(#"{"kind":"lose","N":1}"#), &s)
    #expect(s.players[you].nectar == 2 && s.players[nest].nectar == 0)

    engine.doRaid(raid(#"{"kind":"steal","N":1,"P":1}"#), &s)
    #expect(s.players[you].nectar == 1 && s.players[you].pollen == 0)
    #expect(s.players[nest].nectar == 1 && s.players[nest].pollen == 0, "can't steal what you don't have")

    engine.doRaid(raid(#"{"kind":"gain","N":2}"#), &s)
    #expect(s.players[nest].nectar == 3)

    s.players[you].nectar = 0
    #expect(!engine.raidDoesSomething(raid(#"{"kind":"steal","N":1}"#), s))
    s.players[nest].nectar = 7
    s.players[nest].pollen = 7
    #expect(!engine.raidDoesSomething(raid(#"{"kind":"gain","N":1,"P":1}"#), s))
}

@Test func aPushRaidSlipsYourBeeClosestToClaiming() throws {
    let engine = Engine(cards: cardSet)
    var s = nestsTurn(try soloStarted(engine))
    let long = s.table.max { engine.length($0) < engine.length($1) }!
    guard engine.length(long) >= 3 else { return }
    s.players[you].bees[0] = .track(long, step: 1)
    s.players[you].bees[1] = .track(long, step: 2)
    #expect(engine.pushTarget(s) == 1)
    engine.doRaid(raid(#"{"kind":"push","steps":2}"#), &s)
    #expect(s.players[you].bees[1] == .track(long, step: 0))
    #expect(engine.pushTarget(s) == 0)
    engine.doRaid(raid(#"{"kind":"push","steps":2}"#), &s)
    #expect(s.players[you].bees[0] == .track(long, step: 0), "never below the bottom step")
    #expect(engine.pushTarget(s) == nil && !engine.raidDoesSomething(raid(#"{"kind":"push"}"#), s))
}

@Test func climbAndFlyAllRaidsMoveTheWasps() throws {
    let engine = Engine(cards: cardSet)
    var s = nestsTurn(try soloStarted(engine))
    engine.doRaid(raid(#"{"kind":"flyAll"}"#), &s)
    #expect(!s.players[nest].bees.contains(.home))
    let buzzers = s.players[nest].bees.filter { engine.meadow($0.meadow!).track == .buzz }.count
    #expect(engine.raidDoesSomething(raid(#"{"kind":"climb","track":"buzz"}"#), s) == (buzzers > 0))
    engine.doRaid(raid(#"{"kind":"climb","track":"buzz"}"#), &s)
    let climbed = s.solo!.log.filter { if case .climbed = $0 { true } else if case .claimed = $0 { true } else { false } }.count
    #expect(climbed == buzzers)
}

@Test func theRaidDependsOnTheNestsLevel() throws {
    let engine = Engine(cards: cardSet)
    var s = try soloStarted(engine, strength: 1)
    let levels = cardSet.paperNest.strengths[1].levels
    for (i, level) in levels.enumerated() {
        s.players[nest].level = i
        #expect(engine.currentRaid(s) == level.raid)
    }
}

// MARK: - Dice the nest can't use, rerolls and following

@Test func aDieThatWouldDoNothingIsPutAsideAndCantBeFollowed() throws {
    let engine = Engine(cards: cardSet)
    // No wasp is on a track at the start, so the first Waggle Dance or Buzz rolled is put aside.
    for seed in UInt64(1)...200 {
        var s = nestsTurn(try soloStarted(engine, seed: seed))
        s.players[you].nectar = 0
        s.players[you].pollen = 7
        engine.runNest(&s)
        guard case .rolled(let die, let face) = s.solo!.log.first, face == .dance || face == .buzz else { continue }
        #expect(s.solo!.log[1] == .discarded(die: die))
        // With watches the wasps' turn runs to its end, and the dice are yours again by then.
        if s.active == nest { #expect(s.dice[die].used && s.dice[die].spent) }
        if case .following(let f, _, _) = s.phase { #expect(f != face || s.dice.filter { $0.used && !$0.spent }.count > 0) }
        return
    }
    Issue.record("no seed rolled Waggle Dance or Buzz first")
}

@Test func youMayPayToRerollAWaspDieBeforeItActs() throws {
    let engine = Engine(cards: cardSet)
    for seed in UInt64(1)...200 {
        var s = nestsTurn(try soloStarted(engine, seed: seed))
        s.players[you].nectar = 2
        s.players[you].pollen = 1
        engine.runNest(&s)
        guard case .waspDie(let die) = s.phase else { continue }
        #expect(s.decider == you)
        #expect(Set(engine.legalActions(in: s, for: you)) == [.letWaspGo, .rerollWasp])
        s = try engine.apply(.rerollWasp, by: you, to: s)
        #expect(s.players[you].nectar == 1 && s.players[you].pollen == 0)
        let log = s.solo!.log
        let at = log.firstIndex { if case .rerolled(die, _) = $0 { true } else { false } }
        #expect(at != nil)
        // With nothing left to pay, the rerolled die acts (or is put aside) at once.
        #expect(log[(at ?? 0)...].contains { $0 == .discarded(die: die) || { if case .acted(die, _) = $0 { true } else { false } }($0) })
        return
    }
    Issue.record("never asked about a reroll")
}

@Test func theWaspsSayHowManyDiceAreStillToComeThisTurn() throws {
    let engine = Engine(cards: cardSet)
    for seed in UInt64(1)...200 {
        var s = nestsTurn(try soloStarted(engine, seed: seed))
        s.players[you].nectar = 9
        s.players[you].pollen = 9
        engine.runNest(&s)
        guard case .waspDie = s.phase else { continue }
        let left = engine.waspDiceLeft(s)
        #expect(left > 0, "a reroll was offered with dice still to come")
        // Letting them all be asks no more until the turn is the player's again.
        var asked = 0
        while case .waspDie = s.phase { s = try engine.apply(.letWaspGo, by: you, to: s); asked += 1 }
        #expect(asked <= left + 1)
        #expect(engine.waspDiceLeft(s) == 0)
        return
    }
    Issue.record("never asked about a reroll")
}

@Test func soloGamesFollowTheWaspsWithWatches() throws {
    let engine = Engine(cards: cardSet)
    let s = engine.newSoloGame(hive: "amber", strength: 0, seed: 3)
    #expect(s.usesWatches && s.watchesUsedUp == true)
    #expect(engine.watchActions(for: s.solo!.nest, in: s).isEmpty, "the nest keeps no watches")
}

@Test func everyWaspDieSetsOffOneWatchWithNoLimit() throws {
    let engine = Engine(cards: cardSet)
    let nectar = Watch(face: .nectar, effect: .gather)
    for seed in UInt64(1)...400 {
        var s = nestsTurn(try soloStarted(engine, seed: seed))
        s.players[you].nectar = 0
        s.players[you].pollen = 6
        s.watches![you] = [nectar, nectar, nectar, nectar, nectar, nectar]
        engine.runNest(&s)
        while case .waspDie = s.phase { s = try engine.apply(.letWaspGo, by: you, to: s) }
        #expect(!s.phase.isFollowing, "nobody is asked to follow")
        let nectars = (s.solo?.log ?? []).filter { if case .acted(_, .nectar) = $0 { true } else { false } }.count
        guard nectars >= 2 else { continue }
        let follows = s.players[you].stats.follows
        #expect(follows >= 2, "more than one wasp die set a watch off")
        #expect(s.watches(of: you).count == 6 - follows, "each one used up")
        return
    }
    Issue.record("never rolled two Nectar wasp dice")
}

@Test func olderSoloGamesStillAskAfterOneOfTheFirstThreeWaspDice() throws {
    let engine = Engine(cards: cardSet)
    var followedOnce = false
    for seed in UInt64(1)...300 {
        var s = nestsTurn(try soloStarted(engine, seed: seed))
        s.watches = nil
        s.watchesUsedUp = nil
        s.players[you].nectar = 0
        s.players[you].pollen = 5
        engine.runNest(&s)
        var offers = 0
        while s.active == nest, case .following(_, let queue, let cost) = s.phase {
            offers += 1
            #expect(queue == [you] && cost == cardSet.paperNest.followCost)
            #expect(s.dice.filter { $0.used && !$0.spent }.count <= cardSet.paperNest.followFirst)
            let follow = engine.legalActions(in: s, for: you).first { if case .follow = $0 { true } else { false } }
            if !followedOnce, let follow {
                s = try engine.apply(follow, by: you, to: s)
                #expect(s.players[you].pollen <= 4)
                if case .following = s.phase { #expect(s.active != nest, "only one follow a turn") }
                followedOnce = true
                break
            }
            s = try engine.apply(.pass, by: you, to: s)
        }
        #expect(offers <= cardSet.paperNest.followFirst)
        if followedOnce { return }
    }
    Issue.record("never offered a follow")
}

// MARK: - End of the nest's turn, and winning

@Test func fullNectarGrowsTheNestAndFullPollenSendsTheSwarm() throws {
    let engine = Engine(cards: cardSet)
    var s = nestsTurn(try soloStarted(engine, strength: 0))
    let strength = cardSet.paperNest.strengths[0]
    s.players[nest].nectar = strength.store
    s.players[nest].pollen = strength.store
    engine.endNestTurn(&s)
    #expect(s.players[nest].level == 1 && s.players[nest].pollen == 0)
    #expect(s.solo!.log.first == .grew(level: 1))
    #expect(s.solo!.log.contains(.swarm(strength.swarm)))
    // The sleepy swarm flies a wasp out and gathers Nectar.
    #expect(s.players[nest].bees.filter { $0 != .home }.count == 1)
    #expect(s.players[nest].nectar == 3)
}

@Test func theNestClimbingPastItsTopWins() throws {
    let engine = Engine(cards: cardSet)
    var s = nestsTurn(try soloStarted(engine, strength: 3))
    let strength = cardSet.paperNest.strengths[3]
    s.players[nest].level = strength.levels.count - 1
    s.players[nest].nectar = strength.store
    engine.endNestTurn(&s)
    #expect(s.isOver && s.result?.solo == .nestTopped && s.result?.nestWon == true)
    #expect(s.result?.winners == [nest])
}

@Test func theNestReachingTheTargetWinsAtOnce() throws {
    let engine = Engine(cards: cardSet)
    var s = nestsTurn(try soloStarted(engine))
    let m = s.table[0]
    let others = cardSet.meadows.map(\.num).filter { $0 != m && !s.table.contains($0) }
    var points = 0
    for x in others where points + engine.value(x) + engine.value(m) < cardSet.target {
        s.players[nest].claimed.append(x); s.deck.removeAll { $0 == x }; points += engine.value(x)
    }
    while points + engine.value(m) < cardSet.target {
        let x = s.deck.removeLast(); s.players[nest].claimed.append(x); points += engine.value(x)
    }
    s.players[nest].bees[0] = .track(m, step: engine.length(m) - 1)
    engine.waspAct(engine.meadow(m).track == .waggleDance ? .dance : .buzz, &s)
    engine.checkTarget(&s, actor: nest)
    #expect(s.isOver && s.result?.solo == .nestReachedTarget && s.result?.winners == [nest])
}

@Test func youReachingTheTargetWinsAtOnce() throws {
    let engine = Engine(cards: cardSet)
    var s = try soloStarted(engine)
    let m = s.table[0]
    var points = 0
    while points + engine.value(m) < cardSet.target {
        let x = s.deck.removeLast(); s.players[you].claimed.append(x); points += engine.value(x)
    }
    s.players[you].bees[0] = .track(m, step: engine.length(m) - 1)
    s = withDice(s, [engine.meadow(m).track == .waggleDance ? .dance : .buzz, .fly])
    s = try engine.apply(.useDie(0, .advance(bee: 0)), by: you, to: s)
    #expect(s.isOver && s.result?.solo == .youReachedTarget && s.result?.winners == [you])
    #expect(s.result?.nestWon == false)
    #expect(s.result!.scores[you] == engine.score(s.players[you]) + s.result!.missionPoints[you], "your mission still counts")
}

@Test func runningOutOfMeadowsComparesScores() throws {
    let engine = Engine(cards: cardSet)
    var s = try soloStarted(engine)
    s.players[nest].claimed = Array(s.deck.prefix(2))
    s.deck = []
    s.table = []
    s.players[you].bees = s.players[you].bees.map { _ in .home }
    s.players[nest].bees = s.players[nest].bees.map { _ in .home }
    s.players[you].nectar = 0
    s.players[you].pollen = 0
    s = try engine.apply(.endTurn, by: you, to: s)
    #expect(s.isOver && s.result?.solo == .outOfMeadows)
    #expect(s.result?.nestWon == true)
}

@Test func soloStateSurvivesSavingAndLoading() throws {
    let engine = Engine(cards: cardSet)
    let s = playRandomSolo(engine, strength: 2, seed: 9, stopAfter: 40)
    let back = try JSONDecoder().decode(GameState.self, from: JSONEncoder().encode(s))
    #expect(back == s)
}

// MARK: - Random solo games

/// A whole solo game with random legal moves for you; the nest plays itself.
@discardableResult
func playRandomSolo(_ engine: Engine, strength: Int, seed: UInt64, check: Bool = false, stopAfter: Int = .max) -> GameState {
    var s = engine.newSoloGame(hive: hiveIDs[Int(seed % UInt64(hiveIDs.count))], strength: strength, seed: seed)
    var chooser = SeededRandom(seed: seed &* 31 &+ 7)
    var moves = 0
    while let seat = s.decider, moves < stopAfter {
        moves += 1
        precondition(moves < 100_000, "solo game \(seed) is stuck")
        #expect(seat == 0, "only you ever decide")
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

/// The board parts `replay` has to get right.
private struct Board: Equatable {
    var players: [[String]]
    var table: [Int]
    var deck: [Int]
    init(_ s: GameState) {
        players = s.players.map { ["\($0.bees)", "\($0.nectar)", "\($0.pollen)", "\($0.level)", "\($0.claimed)"] }
        table = s.table
        deck = s.deck
    }
}

@Test func replayingTheNestsEventsEndsWhereTheEngineDid() async throws {
    let engine = Engine(cards: cardSet)
    let counts = await inParallel(TestDepth.seeds(60)) { seed in
        do { return try replayChecks(engine, seed: seed) } catch { Issue.record("seed \(seed): \(error)"); return 0 }
    }
    #expect(counts.reduce(0, +) > counts.count * 5 / 3)
}

/// One random solo game, checking after each move that replaying the nest's events lands on
/// the engine's own state. Returns how many moves were checked.
private func replayChecks(_ engine: Engine, seed: UInt64) throws -> Int {
    var checked = 0
    do {
        var s = engine.newSoloGame(hive: "clover", strength: Int(seed % 4), seed: seed &+ 300)
        var chooser = SeededRandom(seed: seed)
        while let seat = s.decider {
            let action = randomAction(engine, s, seat, &chooser)
            let before = s
            s = try engine.apply(action, by: seat, to: s)
            let log = s.solo!.log
            // The events this move added: all of them when it started the nest's turn.
            let from = before.active == 1 ? before.solo!.log.count : 0
            guard s.players[1].stats.turns > before.players[1].stats.turns || before.active == 1, from < log.count else { continue }
            var shown = before
            if case .follow(let e) = action { shown = engine.followed(e, by: seat, in: before) }
            for event in log[from...] { engine.replay(event, on: &shown) }
            #expect(Board(shown) == Board(s), "seed \(seed) after \(action)")
            checked += 1
        }
    }
    return checked
}

@Test(arguments: 0..<4)
func randomSoloGamesAlwaysFinish(strength: Int) async {
    let engine = Engine(cards: cardSet)
    var nestWins = 0, rounds = 0
    let games = await inParallel(TestDepth.seeds(100)) { seed in
        playRandomSolo(engine, strength: strength, seed: seed &+ UInt64(strength) * 7_000, check: true)
    }
    for (seed, s) in zip(TestDepth.seeds(100), games) {
        guard let result = s.result, let end = result.solo else { Issue.record("seed \(seed) never ended"); return }
        #expect(!result.winners.isEmpty)
        switch end {
        case .nestTopped: #expect(result.winners == [1])
        case .nestReachedTarget: #expect(result.winners == [1] && engine.targetScore(1, in: s) >= cardSet.target)
        case .youReachedTarget: #expect(result.winners == [0] && engine.targetScore(0, in: s) >= cardSet.target)
        case .outOfMeadows: #expect(s.table.isEmpty && s.deck.isEmpty)
        }
        if result.nestWon { nestWins += 1 }
        rounds += s.turn / 2
    }
    print("\(cardSet.paperNest.strengths[strength].name): the wasps won \(nestWins) of \(games.count) random games, \(rounds / games.count) rounds on average")
}
