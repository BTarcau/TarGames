import Foundation
import Testing
@testable import BeeKingdomCore

let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func onlineStarted(_ engine: Engine, players: Int = 3, seed: UInt64 = 7, eachDie: Bool = false) throws -> GameState {
    var s = engine.newOnlineGame(hives: Array(hiveIDs.prefix(players)), seed: seed, followEachDie: eachDie)
    for seat in 0..<players { s = try engine.apply(.keepMission(0), by: seat, to: s) }
    return s
}

/// A log as the server keeps it: numbers the entries and stamps the time.
struct TestLog {
    var entries: [OnlineEntry] = []
    var now = t0
    @discardableResult
    mutating func post(_ p: OnlinePost, by seat: Int, id: String? = nil) -> OnlineEntry {
        let e = OnlineEntry(seq: entries.count + 1, seat: seat, time: now, id: id ?? UUID().uuidString, post: p)
        entries.append(e)
        return e
    }
}

func testSetup(players: Int = 3, seed: UInt64 = 5, eachDie: Bool = false, watches: Bool = false) -> OnlineSetup {
    OnlineSetup(seats: (0..<players).map { OnlineSeat(name: "P\($0)", hive: hiveIDs[$0]) }, seed: seed,
                followEachDie: eachDie, watches: watches, started: t0)
}

// MARK: - Hidden missions

@Test func eachSeatSeesOnlyItsOwnMission() throws {
    let engine = Engine(cards: cardSet)
    let s = engine.newOnlineGame(hives: Array(hiveIDs.prefix(3)), seed: 11, followEachDie: false)
    for seat in 0..<3 {
        let v = engine.view(s, for: seat)
        #expect(v.players[seat].missionChoices == s.players[seat].missionChoices)
        for other in 0..<3 where other != seat {
            #expect(v.players[other].missionChoices.isEmpty)
            #expect(v.players[other].mission == nil)
        }
        // The deck's order and the dice to come aren't sent either.
        #expect(v.deck == s.deck.sorted())
        #expect(v.rng == SeededRandom(seed: 0))
        // Everything else matches.
        #expect(v.table == s.table && v.phase == s.phase && v.players.map(\.nectar) == s.players.map(\.nectar))
    }

    // After the picks, kept missions stay hidden from the others.
    let picked = try onlineStarted(engine)
    let v = engine.view(picked, for: 1)
    #expect(v.players[1].mission == picked.players[1].mission)
    #expect(v.players[0].mission == nil && v.players[2].mission == nil)
}

@Test func missionsAreShownWhenTheGameIsOver() {
    let engine = Engine(cards: cardSet)
    var s = playRandomGame(engine, players: 3, seed: 4)
    #expect(s.isOver)
    s.online = OnlineFollows(eachDie: false)
    let v = engine.view(s, for: 0)
    #expect(v.players.map(\.mission) == s.players.map(\.mission))
}

@Test func viewsOfferTheSameChoicesAsTheFullGame() throws {
    let engine = Engine(cards: cardSet)
    var s = engine.newOnlineGame(hives: Array(hiveIDs.prefix(3)), seed: 21, followEachDie: true)
    var chooser = SeededRandom(seed: 3)
    for _ in 0..<300 {
        guard let seat = s.decider else { break }
        let full = engine.legalActions(in: s, for: seat)
        #expect(engine.legalActions(in: engine.view(s, for: seat), for: seat) == full)
        s = try engine.apply(randomAction(engine, s, seat, &chooser), by: seat, to: s)
    }
}

// MARK: - Acting for the wrong seat, or out of turn

@Test func entriesThatDontFitTheGameAreSkipped() {
    let engine = Engine(cards: cardSet)
    var table = OnlineTable(engine: engine, setup: testSetup())
    var log = TestLog()
    // Seat 1 acting when it's seat 0's decision.
    do { let applied = table.apply(log.post(.action(.keepMission(0), at: 0), by: 1)); #expect(!applied) }
    // Seat 0 sends an action that isn't legal now.
    do { let applied = table.apply(log.post(.action(.endTurn, at: 0), by: 0)); #expect(!applied) }
    do { let applied = table.apply(log.post(.action(.keepMission(1), at: 0), by: 0)); #expect(applied) }
    #expect(table.decisions == 1)
    // A move made on an old state (sent twice, say) is skipped, not applied again.
    do { let applied = table.apply(log.post(.action(.keepMission(1), at: 0), by: 0)); #expect(!applied) }
    #expect(table.state.phase == .choosingMission(seat: 1))
    // An entry seen before is ignored.
    do { let applied = table.apply(log.entries[2]); #expect(!applied) }
    #expect(table.seq == 4)
    // A seat that isn't at the table.
    do { let applied = table.apply(log.post(.action(.keepMission(0), at: 1), by: 7)); #expect(!applied) }
}

@Test func everyPhoneWorksOutTheSameGame() {
    let engine = Engine(cards: cardSet)
    var log = TestLog()
    var table = OnlineTable(engine: engine, setup: testSetup())
    for seat in 0..<3 { table.apply(log.post(.action(.keepMission(0), at: table.decisions), by: seat)) }
    // A phone that opens the game later replays the same log.
    var late = OnlineTable(engine: engine, setup: testSetup())
    for e in log.entries { late.apply(e) }
    #expect(late.state == table.state && late.decisions == table.decisions && late.since == table.since)
}

// MARK: - Following after the turn

@Test func followersDecideAfterTheTurnInSeatOrder() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try onlineStarted(engine), [.nectar, .pollen])
    for seat in s.players.indices { s.players[seat].pollen = 5 }
    s = try onPollenFlowers(engine, s)
    s = try engine.apply(.useDie(0, .gather), by: 0, to: s)
    // Nobody is asked during the turn.
    #expect(s.phase == .playing && s.decider == 0)
    s = try engine.apply(.useDie(1, .gather), by: 0, to: s)
    #expect(s.online?.offers.map(\.face) == [.nectar, .pollen])
    s = try engine.apply(.endTurn, by: 0, to: s)

    // Seat 1 decides on both dice, then seat 2; then it's seat 1's turn.
    #expect(s.phase == .following(face: .nectar, queue: [1], cost: 1))
    s = try engine.apply(.follow(.gather), by: 1, to: s)
    #expect(s.phase == .following(face: .pollen, queue: [1], cost: 1))
    s = try engine.apply(.pass, by: 1, to: s)
    #expect(s.phase == .following(face: .nectar, queue: [2], cost: 1))
    #expect(throws: EngineError.notYourTurn) { try engine.apply(.pass, by: 1, to: s) }
    s = try engine.apply(.pass, by: 2, to: s)
    s = try engine.apply(.follow(.gather), by: 2, to: s)
    #expect(s.phase == .playing && s.active == 1 && s.turn == 2)
    #expect(s.players[1].stats.follows == 1 && s.players[2].stats.follows == 1)
    #expect(s.online == OnlineFollows(eachDie: false))
}

@Test func aFollowerWhoCantPayIsSkipped() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try onlineStarted(engine), [.nectar])
    s.players[1].pollen = 0
    s.players[2].pollen = 3
    s = try engine.apply(.useDie(0, .gather), by: 0, to: s)
    s = try engine.apply(.endTurn, by: 0, to: s)
    #expect(s.phase == .following(face: .nectar, queue: [2], cost: 1))
}

@Test func aTurnWithNoDiceUsedGoesStraightOn() throws {
    let engine = Engine(cards: cardSet)
    var s = try onlineStarted(engine)
    s = try engine.apply(.endTurn, by: 0, to: s)
    #expect(s.phase == .playing && s.active == 1)
}

@Test func lilyOfTheValleyPaysOnceTheFollowsAreIn() throws {
    let perFollower = MeadowPowers.table.first { if case .perFollower = $0.value { true } else { false } }!
    guard case .perFollower(let r) = perFollower.value else { return }
    let engine = Engine(cards: cardSet)
    var s = withDice(try onlineStarted(engine), [.garden, .nectar])
    s.players[0].claimed = [perFollower.key]
    s.table.removeAll { $0 == perFollower.key }
    s.deck.removeAll { $0 == perFollower.key }
    for seat in s.players.indices { s.players[seat].pollen = 3; s.players[seat].nectar = 3 }
    // The others can't afford to grow, so the Garden die is nothing to them.
    for seat in 1..<s.players.count { s.players[seat].nectar = 1; s.players[seat].pollen = 2 }
    let before = s.players[0].resource(r)
    s = try engine.apply(.useDie(0, .usePower(meadow: perFollower.key, .nothing)), by: 0, to: s)
    #expect(s.players[0].resource(r) == before, "nothing until the follows are in")
    s = try engine.apply(.useDie(1, .gather), by: 0, to: s)
    let afterGather = s.players[0].resource(r)
    s = try engine.apply(.endTurn, by: 0, to: s)
    // Seat 1 follows one die, seat 2 passes on everything.
    s = try engine.apply(.follow(.gather), by: 1, to: s)
    while s.decider == 1 { s = try engine.apply(.pass, by: 1, to: s) }
    while s.decider == 2, s.phase.isFollowing { s = try engine.apply(.pass, by: 2, to: s) }
    #expect(s.active == 1)
    #expect(s.players[0].resource(r) == min(engine.cards.maxResource, afterGather + 1))
}

// MARK: - Time limits

@Test func lateDecisionsArePassedForThePlayer() {
    let engine = Engine(cards: cardSet)
    var table = OnlineTable(engine: engine, setup: testSetup(seed: 9))
    var log = TestLog()
    // Mission choice: 24 hours, then the first mission is kept. A pass posted too early is skipped.
    let first = table.state.players[0].missionChoices[0]
    log.now = t0.addingTimeInterval(23 * 3600)
    #expect(!table.isLate(now: log.now))
    do { let applied = table.apply(log.post(.timeout(at: 0), by: 1)); #expect(!applied) }
    log.now = t0.addingTimeInterval(24 * 3600)
    #expect(table.isLate(now: log.now))
    do { let applied = table.apply(log.post(.timeout(at: 0), by: 1)); #expect(applied) }
    #expect(table.state.players[0].mission == first)
    #expect(table.state.phase == .choosingMission(seat: 1))
    #expect(table.timeouts == [1, 0, 0])
    // Two phones both saw the time run out: the second pass is skipped.
    do { let applied = table.apply(log.post(.timeout(at: 0), by: 2)); #expect(!applied) }
    // So is the late player's own move, made on the old state.
    do { let applied = table.apply(log.post(.action(.keepMission(1), at: 0), by: 0)); #expect(!applied) }
    #expect(table.state.players[0].mission == first)

    for seat in 1..<3 { table.apply(log.post(.action(.keepMission(0), at: table.decisions), by: seat)) }
    #expect(table.state.phase == .playing && table.since == log.now)
    // The turn waits 24 hours from its start, then it's ended for seat 0.
    #expect(table.deadline == log.now.addingTimeInterval(24 * 3600))
    log.now = log.now.addingTimeInterval(24 * 3600)
    do { let applied = table.apply(log.post(.timeout(at: table.decisions), by: 2)); #expect(applied) }
    #expect(table.state.active == 1 && table.timeouts == [2, 0, 0])
}

@Test func followsWaitFiveHours() throws {
    let engine = Engine(cards: cardSet)
    var table = OnlineTable(engine: engine, setup: testSetup(seed: 9, eachDie: true))
    var log = TestLog()
    for seat in 0..<3 { table.apply(log.post(.action(.keepMission(0), at: table.decisions), by: seat)) }
    // Use every die until someone may follow.
    var guardCount = 0
    while !table.state.phase.isFollowing, table.state.decider == 0, guardCount < 20 {
        guardCount += 1
        let a = engine.legalActions(in: table.state, for: 0).first { if case .useDie = $0 { true } else { false } } ?? .endTurn
        table.apply(log.post(.action(a, at: table.decisions), by: 0))
    }
    try #require(table.state.phase.isFollowing)
    let follower = table.state.decider!
    #expect(table.deadline == log.now.addingTimeInterval(5 * 3600))
    log.now = log.now.addingTimeInterval(5 * 3600)
    do { let applied = table.apply(log.post(.timeout(at: table.decisions), by: 0)); #expect(applied) }
    #expect(table.timeouts[follower] == 1)
}

// MARK: - Leaving

@Test func aPlayerWhoLeftIsPassedForAtOnce() {
    let engine = Engine(cards: cardSet)
    var table = OnlineTable(engine: engine, setup: testSetup())
    var log = TestLog()
    table.apply(log.post(.action(.keepMission(0), at: 0), by: 0))
    table.apply(log.post(.leave, by: 1))
    // Seat 1's mission is kept for them, so it's seat 2's choice now.
    #expect(table.state.phase == .choosingMission(seat: 2))
    #expect(table.state.players[1].mission != nil)
    table.apply(log.post(.action(.keepMission(0), at: table.decisions), by: 2))
    table.apply(log.post(.action(.endTurn, at: table.decisions), by: 0))
    // Seat 1's turn is ended at once: seat 2 is up.
    #expect(table.state.active == 2 && table.state.decider == 2)
    #expect(table.deadline != nil)
    // A player who left can't act any more.
    do { let applied = table.apply(log.post(.endVote(agree: true), by: 1)); #expect(!applied) }
}

// MARK: - Whole games through the log

/// Plays a game the way phones do: each phone replays the shared log into its own table, sees
/// only its `SeatView`, and posts what its player does. Some posts come twice, from the wrong
/// seat, or out of turn; some decisions run out of time and another phone posts the pass; the
/// others change their watches in the middle of turns. Every phone ends with the same game.
@discardableResult
private func playOnlineGame(_ engine: Engine, players: Int, seed: UInt64, eachDie: Bool, watches: Bool = false) throws -> OnlineTable {
    let setup = testSetup(players: players, seed: seed, eachDie: eachDie, watches: watches)
    var log = TestLog()
    var phones = (0..<players).map { _ in OnlineTable(engine: engine, setup: setup) }
    var chooser = SeededRandom(seed: seed &* 17 &+ 3)
    var steps = 0
    func catchUp(_ p: Int) { for e in log.entries.dropFirst(phones[p].seq) { phones[p].apply(e) } }
    while true {
        // The deciding phone catches up with the log first.
        let decider = phones[0].state.decider
        guard let seat = decider, !phones[0].isFinished else { break }
        catchUp(seat)
        steps += 1
        precondition(steps < 100_000, "online game \(seed) is stuck")
        let view = phones[seat].view(for: seat)
        #expect(view.state.players.indices.allSatisfy { $0 == seat || view.state.players[$0].mission == nil })

        if chooser.int(below: 40) == 0 {
            // The phone goes quiet; another one posts the pass once the time is up.
            log.now = view.deadline!
            let other = (seat + 1) % players
            catchUp(other)
            #expect(phones[other].isLate(now: log.now))
            log.post(.timeout(at: phones[other].decisions), by: other)
        } else {
            let action = randomAction(engine, view.state, seat, &chooser)
            let post = OnlinePost.action(action, at: phones[seat].decisions)
            if chooser.int(below: 25) == 0 {
                // Someone else acts out of turn.
                log.post(post, by: (seat + 1) % players)
            }
            log.now = log.now.addingTimeInterval(Double(chooser.int(below: 600)))
            log.post(post, by: seat)
            if chooser.int(below: 25) == 0 { log.post(post, by: seat) }   // sent twice
        }
        // Now and then another hive changes its watch mid-turn.
        if watches, chooser.int(below: 6) == 0 {
            let other = (seat + 1 + chooser.int(below: players - 1)) % players
            catchUp(other)
            let options = engine.watchOptions(for: other, in: phones[other].state)
            if !options.isEmpty { log.post(.action(.watch(options[chooser.int(below: options.count)]), at: 0), by: other) }
        }
        catchUp(0)
        checkInvariants(engine, phones[0].state, seed: seed)
        if !eachDie, !watches, case .following(_, let queue, _) = phones[0].state.phase { #expect(queue.count == 1) }
    }
    for p in phones.indices {
        catchUp(p)
        #expect(phones[p].state == phones[0].state && phones[p].moves == phones[0].moves)
    }
    return phones[0]
}

@Test(arguments: 2...4)
func randomOnlineGamesAlwaysFinish(players: Int) throws {
    let engine = Engine(cards: cardSet)
    for seed in TestDepth.seeds(100) {
        // A third of the games follow after each die, a third after the turn, a third with watches.
        let table = try playOnlineGame(engine, players: players, seed: seed &+ UInt64(players) * 70_000,
                                       eachDie: seed % 3 == 0, watches: seed % 3 == 2)
        guard let result = table.state.result else { Issue.record("seed \(seed) never ended"); return }
        #expect(!result.winners.isEmpty)
        #expect(table.state.online != nil)
        let s = table.state
        let reachedTarget = s.firstToTarget != nil   // a met mission can count, then stop being met
        #expect(reachedTarget || (s.table.isEmpty && s.deck.isEmpty), "seed \(seed) ended early")
    }
}

@Test func entriesTravelAsJSON() throws {
    let e = OnlineEntry(seq: 3, seat: 1, time: t0, id: "a",
                        post: .action(.useDie(0, .fly(bee: 1, to: .track(4), power: .bee(2))), at: 12))
    let data = try JSONEncoder().encode(e.post)
    #expect(data.count < 200, "\(data.count) bytes")
    #expect(try JSONDecoder().decode(OnlinePost.self, from: data) == e.post)
}

@Test func savedGamesFromBeforeOnlinePlayStillLoad() throws {
    let engine = Engine(cards: cardSet)
    let s = try started(engine)
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
    json["online"] = nil
    let old = try JSONSerialization.data(withJSONObject: json)
    #expect(try JSONDecoder().decode(GameState.self, from: old) == s)
}


// MARK: - Following after each die

@Test func followingAfterEachDieAsksTheOthersRightAway() throws {
    let engine = Engine(cards: cardSet)
    var s = withDice(try onlineStarted(engine, eachDie: true), [.nectar, .pollen])
    for seat in s.players.indices { s.players[seat].pollen = 5 }
    s = try onPollenFlowers(engine, s)
    s = try engine.apply(.useDie(0, .gather), by: 0, to: s)
    // Both others may follow the first die before the second is used.
    #expect(s.phase == .following(face: .nectar, queue: [1, 2], cost: 1))
    s = try engine.apply(.follow(.gather), by: 1, to: s)
    #expect(s.phase == .following(face: .nectar, queue: [2], cost: 1))
    s = try engine.apply(.pass, by: 2, to: s)
    #expect(s.phase == .playing && s.decider == 0)
    s = try engine.apply(.useDie(1, .gather), by: 0, to: s)
    #expect(s.phase == .following(face: .pollen, queue: [1, 2], cost: 1))
    s = try engine.apply(.pass, by: 1, to: s)
    s = try engine.apply(.pass, by: 2, to: s)
    s = try engine.apply(.endTurn, by: 0, to: s)
    // Nobody is asked again after the turn.
    #expect(s.phase == .playing && s.active == 1)
    #expect(s.online == OnlineFollows(eachDie: true))
}

@Test func onlineGamesFromBeforeTheChoiceFollowAfterTheTurn() throws {
    let engine = Engine(cards: cardSet)
    let s = try onlineStarted(engine, eachDie: false)
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as! [String: Any]
    var online = json["online"] as! [String: Any]
    online["eachDie"] = nil
    json["online"] = online
    let old = try JSONDecoder().decode(GameState.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(old.online?.afterTurn == true)
    #expect(old.followsAfterTurn)
}

// MARK: - Ending early

@Test func everyoneMustAgreeToEndEarly() {
    let engine = Engine(cards: cardSet)
    var table = OnlineTable(engine: engine, setup: testSetup(eachDie: true))
    var log = TestLog()
    table.apply(log.post(.endVote(agree: true), by: 0))
    #expect(table.endVote == EndVote(proposer: 0, agreed: [0]))
    #expect(!table.endVoteWaits(on: 0) && table.endVoteWaits(on: 1))
    table.apply(log.post(.endVote(agree: true), by: 1))
    #expect(!table.endedEarly)
    // One "keep playing" drops it.
    table.apply(log.post(.endVote(agree: false), by: 2))
    #expect(table.endVote == nil && !table.endedEarly)
    // "Keep playing" with nothing asked does nothing.
    do { let applied = table.apply(log.post(.endVote(agree: false), by: 2)); #expect(!applied) }

    table.apply(log.post(.endVote(agree: true), by: 2))
    table.apply(log.post(.endVote(agree: true), by: 0))
    table.apply(log.post(.endVote(agree: true), by: 1))
    #expect(table.endedEarly && table.endVote == nil)
    #expect(table.deadline == nil)
    // Nothing more can be played, and nobody is passed for.
    do { let applied = table.apply(log.post(.action(.keepMission(0), at: 0), by: 0)); #expect(!applied) }
    log.now = t0.addingTimeInterval(1_000_000)
    do { let applied = table.apply(log.post(.timeout(at: 0), by: 1)); #expect(!applied) }
}

@Test func playersWhoLeftDontHoldUpEndingEarly() {
    let engine = Engine(cards: cardSet)
    var table = OnlineTable(engine: engine, setup: testSetup(eachDie: true))
    var log = TestLog()
    table.apply(log.post(.endVote(agree: true), by: 0))
    table.apply(log.post(.leave, by: 2))
    #expect(!table.endedEarly)
    // Seat 2 left: once seat 1 agrees, that's everyone still in.
    table.apply(log.post(.endVote(agree: true), by: 1))
    #expect(table.endedEarly)
}

/// Every hive with two bees on Pollen flowers and one at home, so gathering either (and following
/// it, for 1 Pollen) gains something.
func onPollenFlowers(_ engine: Engine, _ s: GameState) throws -> GameState {
    var s = s
    let flowers = s.table.filter { engine.meadow($0).res == .pollen }
    try #require(flowers.count >= 2)
    for seat in s.players.indices {
        s.players[seat].bees = [.flower(flowers[0]), .flower(flowers[1]), .home]
    }
    return s
}
