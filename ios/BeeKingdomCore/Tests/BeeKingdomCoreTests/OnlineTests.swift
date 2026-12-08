import Foundation
import Testing
@testable import BeeKingdomCore

private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func onlineStarted(_ engine: Engine, players: Int = 3, seed: UInt64 = 7, eachDie: Bool = false) throws -> GameState {
    var s = engine.newOnlineGame(hives: Array(hiveIDs.prefix(players)), seed: seed, followEachDie: eachDie)
    for seat in 0..<players { s = try engine.apply(.keepMission(0), by: seat, to: s) }
    return s
}

/// The error the host gives for this move, without changing it.
private func rejection(_ host: OnlineHost, _ m: SeatMove, from sender: Int, now: Date) -> OnlineError? {
    var copy = host
    do { try copy.receive(m, from: sender, now: now); return nil } catch { return error as? OnlineError }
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

@Test func aPhoneCanOnlyActForItsOwnSeat() throws {
    let engine = Engine(cards: cardSet)
    var host = OnlineHost(engine: engine,
                          match: OnlineHost.newMatch(engine: engine, hives: Array(hiveIDs.prefix(3)),
                                                     names: ["A", "B", "C"], seed: 5, followEachDie: false, now: t0))
    // Seat 1's phone sends a move for seat 0.
    #expect(rejection(host, SeatMove(seat: 0, action: .keepMission(0), move: 0), from: 1, now: t0) == OnlineError.notYourSeat)
    // Seat 1 acting when it's seat 0's decision.
    #expect(rejection(host, SeatMove(seat: 1, action: .keepMission(0), move: 0), from: 1, now: t0) == OnlineError.engine(.notYourTurn))
    // Seat 0 sends an action that isn't legal now.
    #expect(rejection(host, SeatMove(seat: 0, action: .endTurn, move: 0), from: 0, now: t0) == OnlineError.engine(.illegal(.endTurn)))
    try host.receive(SeatMove(seat: 0, action: .keepMission(1), move: 0), from: 0, now: t0)
    #expect(host.match.moves == 1)
    // A move made on an old state (sent twice, say) is turned down, not applied again.
    #expect(rejection(host, SeatMove(seat: 0, action: .keepMission(1), move: 0), from: 0, now: t0) == OnlineError.stale)
    #expect(host.match.state.phase == .choosingMission(seat: 1))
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

@Test func lateDecisionsArePassedForThePlayer() throws {
    let engine = Engine(cards: cardSet)
    var host = OnlineHost(engine: engine,
                          match: OnlineHost.newMatch(engine: engine, hives: Array(hiveIDs.prefix(3)),
                                                     names: ["A", "B", "C"], seed: 9, followEachDie: false, now: t0))
    // Mission choice: 24 hours, then the first mission is kept.
    let first = host.match.state.players[0].missionChoices[0]
    do { let late = host.passIfLate(now: t0.addingTimeInterval(23 * 3600)); #expect(!late) }
    do { let late = host.passIfLate(now: t0.addingTimeInterval(24 * 3600)); #expect(late) }
    #expect(host.match.state.players[0].mission == first)
    #expect(host.match.state.phase == .choosingMission(seat: 1))
    #expect(host.match.timeouts == [1, 0, 0])

    var now = t0.addingTimeInterval(24 * 3600)
    for seat in 1..<3 { try host.receive(SeatMove(seat: seat, action: .keepMission(0), move: host.match.moves), from: seat, now: now) }

    // Seat 0 uses a gather die, then goes quiet: after 24 hours the turn is ended for them.
    var s = host.match.state
    s.dice = [Die(face: .nectar)]
    for seat in s.players.indices { s.players[seat].pollen = 3 }
    var m = host.match; m.state = s; host = OnlineHost(engine: engine, match: m)
    try host.receive(SeatMove(seat: 0, action: .useDie(0, .gather), move: host.match.moves), from: 0, now: now)
    now = now.addingTimeInterval(23 * 3600)
    do { let late = host.passIfLate(now: now); #expect(!late) }
    now = now.addingTimeInterval(3600)
    do { let late = host.passIfLate(now: now); #expect(late) }
    #expect(host.match.state.phase == .following(face: .nectar, queue: [1], cost: 1))

    // Follows wait 5 hours, then count as passes.
    #expect(host.view(for: 1).deadline == now.addingTimeInterval(5 * 3600))
    do { let late = host.passIfLate(now: now.addingTimeInterval(4 * 3600)); #expect(!late) }
    do { let late = host.passIfLate(now: now.addingTimeInterval(5 * 3600)); #expect(late) }
    now = now.addingTimeInterval(5 * 3600)
    #expect(host.match.state.phase == .following(face: .nectar, queue: [2], cost: 1))
    do { let late = host.passIfLate(now: now.addingTimeInterval(5 * 3600)); #expect(late) }
    #expect(host.match.state.phase == .playing && host.match.state.active == 1)
    #expect(host.match.timeouts == [2, 1, 1])
}

@Test func matchDataFitsInGameCenter() throws {
    let engine = Engine(cards: cardSet)
    var match = OnlineHost.newMatch(engine: engine, hives: Array(hiveIDs.prefix(5)),
                                    names: (1...5).map { "Player \($0)" }, seed: 1, followEachDie: true, now: t0)
    match.state = playRandomGame(engine, players: 5, seed: 12)
    match.recent = Array(repeating: SeatMove(seat: 0, action: .useDie(0, .fly(bee: 0, to: .track(1), power: nil)), move: 1),
                         count: OnlineMatch.recentKept)
    let data = try match.encoded()
    #expect(data.count < 16_000, "\(data.count) bytes")
    #expect(try OnlineMatch.decoded(from: data) == match)
}

// MARK: - Whole games through the host/guest messages

/// Plays a game the way phones do: the host holds the match, each phone sees only its `SeatView`
/// and sends `SeatMove`s. The host moves to the deciding phone each time, rebuilt from the saved
/// match data, as with Game Center's turn-based matches. Some moves arrive from the wrong phone,
/// twice, or out of turn, and some decisions run out of time.
@discardableResult
private func playOnlineGame(_ engine: Engine, players: Int, seed: UInt64, eachDie: Bool) throws -> OnlineMatch {
    var now = t0
    var saved = try OnlineHost.newMatch(engine: engine, hives: Array(hiveIDs.prefix(players)),
                                        names: (0..<players).map { "P\($0)" }, seed: seed, followEachDie: eachDie, now: now).encoded()
    var chooser = SeededRandom(seed: seed &* 17 &+ 3)
    var moves = 0
    while true {
        var host = OnlineHost(engine: engine, match: try OnlineMatch.decoded(from: saved))
        guard let seat = host.match.state.decider else { break }
        moves += 1
        precondition(moves < 100_000, "online game \(seed) is stuck")
        let view = host.view(for: seat)
        #expect(view.state.players.indices.allSatisfy { $0 == seat || view.state.players[$0].mission == nil })

        // Now and then a phone goes quiet and the time runs out.
        if chooser.int(below: 40) == 0 {
            now = view.deadline!
            do { let late = host.passIfLate(now: now); #expect(late) }
        } else {
            let action = randomAction(engine, view.state, seat, &chooser)
            let move = SeatMove(seat: seat, action: action, move: view.moves)
            // Now and then another phone tries to send it, or someone else acts out of turn.
            if chooser.int(below: 25) == 0 {
                let other = (seat + 1) % players
                #expect(rejection(host, move, from: other, now: now) == OnlineError.notYourSeat)
                let mine = SeatMove(seat: other, action: action, move: view.moves)
                #expect(rejection(host, mine, from: other, now: now) == OnlineError.engine(.notYourTurn))
            }
            now = now.addingTimeInterval(Double(chooser.int(below: 600)))
            try host.receive(move, from: seat, now: now)
            if chooser.int(below: 25) == 0 {
                #expect(rejection(host, move, from: seat, now: now) == OnlineError.stale)
            }
        }
        checkInvariants(engine, host.match.state, seed: seed)
        // After the turn, one follower at a time decides; after each die, everyone in turn.
        if !eachDie, case .following(_, let queue, _) = host.match.state.phase { #expect(queue.count == 1) }
        saved = try host.match.encoded()
        #expect(saved.count < 64_000)
    }
    return try OnlineMatch.decoded(from: saved)
}

@Test(arguments: 2...4)
func randomOnlineGamesAlwaysFinish(players: Int) throws {
    let engine = Engine(cards: cardSet)
    for seed in TestDepth.seeds(100) {
        // Half the games follow after each die, half after the turn.
        let match = try playOnlineGame(engine, players: players, seed: seed &+ UInt64(players) * 70_000, eachDie: seed % 2 == 0)
        guard let result = match.state.result else { Issue.record("seed \(seed) never ended"); return }
        #expect(!result.winners.isEmpty)
        #expect(match.state.online != nil)
        let s = match.state
        let reachedTarget = s.firstToTarget != nil   // a met mission can count, then stop being met
        #expect(reachedTarget || (s.table.isEmpty && s.deck.isEmpty), "seed \(seed) ended early")
    }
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

@Test func everyoneMustAgreeToEndEarly() throws {
    let engine = Engine(cards: cardSet)
    var host = OnlineHost(engine: engine,
                          match: OnlineHost.newMatch(engine: engine, hives: Array(hiveIDs.prefix(3)),
                                                     names: ["A", "B", "C"], seed: 5, followEachDie: true, now: t0))
    let all = [0, 1, 2]
    host.proposeEnd(by: 0, stillIn: all)
    #expect(host.match.endVote == EndVote(proposer: 0, agreed: [0]))
    #expect(!host.endVoteWaits(on: 0) && host.endVoteWaits(on: 1))
    host.answerEnd(by: 1, agree: true, stillIn: all)
    #expect(!host.match.isEndedEarly)
    // One "keep playing" drops it.
    host.answerEnd(by: 2, agree: false, stillIn: all)
    #expect(host.match.endVote == nil && !host.match.isEndedEarly)

    host.proposeEnd(by: 2, stillIn: all)
    host.answerEnd(by: 0, agree: true, stillIn: all)
    host.answerEnd(by: 1, agree: true, stillIn: all)
    #expect(host.match.isEndedEarly && host.match.endVote == nil)
    #expect(host.match.deadline == nil)
    // Nothing more can be played, and nobody is passed for.
    #expect(rejection(host, SeatMove(seat: 0, action: .keepMission(0), move: host.match.moves), from: 0, now: t0) == .endedEarly)
    do { let late = host.passIfLate(now: t0.addingTimeInterval(1_000_000)); #expect(!late) }
    let data = try host.match.encoded()
    #expect(try OnlineMatch.decoded(from: data).isEndedEarly)
}

@Test func playersWhoLeftDontHoldUpEndingEarly() throws {
    let engine = Engine(cards: cardSet)
    var host = OnlineHost(engine: engine,
                          match: OnlineHost.newMatch(engine: engine, hives: Array(hiveIDs.prefix(3)),
                                                     names: ["A", "B", "C"], seed: 5, followEachDie: true, now: t0))
    host.proposeEnd(by: 0, stillIn: [0, 1, 2])
    // Seat 2 leaves: once seat 1 agrees, that's everyone still in.
    host.answerEnd(by: 1, agree: true, stillIn: [0, 1])
    #expect(host.match.isEndedEarly)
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
