import Foundation
import Testing
@testable import BeeKingdomCore

let t0 = Date(timeIntervalSince1970: 1_800_000_000)

private func onlineStarted(_ engine: Engine, players: Int = 3, seed: UInt64 = 7, eachDie: Bool = false) throws -> GameState {
    var s = engine.newOnlineGame(hives: Array(hiveIDs.prefix(players)), seed: seed, followEachDie: eachDie)
    for seat in 0..<players { s = try engine.apply(.keepMission(0), by: seat, to: s) }
    return s
}

func newTestMatch(_ engine: Engine, players: Int = 3, seed: UInt64 = 5) -> OnlineMatch {
    OnlineHost.newMatch(engine: engine, hives: Array(hiveIDs.prefix(players)),
                        names: (0..<players).map { "P\($0)" }, seed: seed, now: t0)
}

/// What the host turns a move down for, without applying it.
private func rejection(_ host: OnlineHost, _ m: SeatMove, from sender: Int) -> OnlineError? {
    var copy = host
    do { try copy.receive(m, from: sender, now: t0, watches: host.match.state.watches); return nil }
    catch let e as OnlineError { return e }
    catch { return nil }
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
    var host = OnlineHost(engine: engine, match: newTestMatch(engine))
    // Seat 1 acting for seat 0, or out of turn.
    #expect(rejection(host, SeatMove(seat: 0, action: .keepMission(0), move: 0), from: 1) == .notYourSeat)
    #expect(rejection(host, SeatMove(seat: 1, action: .keepMission(0), move: 0), from: 1) == .engine(.notYourTurn))
    // Not legal now.
    #expect(rejection(host, SeatMove(seat: 0, action: .endTurn, move: 0), from: 0) == .engine(.illegal(.endTurn)))
    try host.receive(SeatMove(seat: 0, action: .keepMission(1), move: 0), from: 0, now: t0, watches: nil)
    #expect(host.match.moves == 1 && host.match.state.phase == .choosingMission(seat: 1))
    // Made on an old state (sent twice, say).
    #expect(rejection(host, SeatMove(seat: 0, action: .keepMission(1), move: 0), from: 0) == .stale)
}

@Test func onlineGamesUseWatchesThatAreUsedUp() {
    let engine = Engine(cards: cardSet)
    let m = newTestMatch(engine)
    #expect(m.state.usesWatches && m.state.watchesUsedUp == true)
    #expect(m.version == OnlineMatch.currentVersion)
    // Pass-and-play watch games keep a watch set after it goes off.
    #expect(engine.newGame(hives: Array(hiveIDs.prefix(3)), seed: 5, watches: true).watchesUsedUp == nil)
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
    var host = OnlineHost(engine: engine, match: newTestMatch(engine, seed: 9))
    // Mission choice: 24 hours, then the first mission is kept.
    let first = host.match.state.players[0].missionChoices[0]
    do { let r = host.passIfLate(now: t0.addingTimeInterval(23 * 3600)); #expect(!r) }
    do { let r = host.passIfLate(now: t0.addingTimeInterval(24 * 3600)); #expect(r) }
    #expect(host.match.state.players[0].mission == first)
    #expect(host.match.state.phase == .choosingMission(seat: 1))
    #expect(host.match.timeouts == [1, 0, 0])
    // The late player's own move, made on the old state, is turned down.
    #expect(rejection(host, SeatMove(seat: 0, action: .keepMission(1), move: 0), from: 0) == .stale)

    var now = t0.addingTimeInterval(25 * 3600)
    for seat in 1..<3 {
        try host.receive(SeatMove(seat: seat, action: .keepMission(0), move: host.match.moves), from: seat, now: now, watches: nil)
    }
    #expect(host.match.state.phase == .playing && host.match.since == now)
    // The turn waits 24 hours from its start, then it's ended for seat 0.
    #expect(host.match.deadline == now.addingTimeInterval(24 * 3600))
    now = now.addingTimeInterval(24 * 3600)
    do { let r = host.passIfLate(now: now); #expect(r) }
    #expect(host.match.state.active == 1 && host.match.timeouts == [2, 0, 0])
    // The skips are marked, for the log; moves the players made aren't.
    #expect(host.match.recent.map(\.skipped) == [.late, nil, nil, .late])
    // The marks survive saving, and reach the other phones.
    let saved = try OnlineMatch.decoded(from: host.match.encoded())
    #expect(OnlineHost(engine: engine, match: saved).view(for: 1).recent.map(\.skipped) == [.late, nil, nil, .late])
    // A player who left is marked as that.
    do { let r = host.passFor(1, now: now); #expect(r) }
    #expect(host.match.recent.last?.skipped == .left)
}

/// Games saved before skips were marked still open.
@Test func aMoveSavedWithoutASkipMarkStillReads() throws {
    let move = SeatMove(seat: 1, action: .endTurn, move: 7)
    let json = try JSONEncoder().encode(move)
    #expect(!String(decoding: json, as: UTF8.self).contains("skipped"))
    #expect(try JSONDecoder().decode(SeatMove.self, from: json) == move)
}

// MARK: - Which copy is newer

/// A phone keeps its own copy over Game Center's only when its copy carries on from that one,
/// not when it has more moves that went another way.
@Test func aCopyContinuesOnlyFromItsOwnPast() throws {
    let engine = Engine(cards: cardSet)
    var host = OnlineHost(engine: engine, match: newTestMatch(engine))
    try host.receive(SeatMove(seat: 0, action: .keepMission(0), move: 0), from: 0, now: t0, watches: nil)
    let base = host.match
    var a = host
    for seat in 1..<3 { try a.receive(SeatMove(seat: seat, action: .keepMission(0), move: a.match.moves), from: seat, now: t0, watches: nil) }
    var b = host
    try b.receive(SeatMove(seat: 1, action: .keepMission(1), move: 1), from: 1, now: t0, watches: nil)
    #expect(a.match.continues(base))
    #expect(b.match.continues(base))
    #expect(!a.match.continues(b.match))
    #expect(!base.continues(a.match))
    #expect(!base.continues(base))
    #expect(base.continues(newTestMatch(engine)))
}

// MARK: - Leaving

@Test func aPlayerWhoLeftIsPassedFor() throws {
    let engine = Engine(cards: cardSet)
    var host = OnlineHost(engine: engine, match: newTestMatch(engine))
    try host.receive(SeatMove(seat: 0, action: .keepMission(0), move: 0), from: 0, now: t0, watches: nil)
    do { let r = host.passFor(1, now: t0); #expect(r) }
    #expect(host.match.state.phase == .choosingMission(seat: 2))
    #expect(host.match.state.players[1].mission != nil)
    // Only the seat whose decision it is.
    do { let r = host.passFor(0, now: t0); #expect(!r) }
}

// MARK: - Whole games through Game Center

/// Plays a game the way phones do: the phone holding the game rebuilds the host from the saved
/// match data, as with Game Center's turn-based matches, and each phone sees only its
/// `SeatView`. The others set watches at any time (on the watch server, here `book`); before each
/// move the host gets the book, and the watches that go off come back used up. Now and then the
/// server can't be reached, a decision runs out of time, or a move comes from the wrong phone.
@discardableResult
private func playOnlineGame(_ engine: Engine, players: Int, seed: UInt64) throws -> OnlineMatch {
    var now = t0
    var saved = try newTestMatch(engine, players: players, seed: seed).encoded()
    var book = [WatchStack](repeating: [], count: players)
    var chooser = SeededRandom(seed: seed &* 17 &+ 3)
    var moves = 0
    var fired = 0
    while true {
        var host = OnlineHost(engine: engine, match: try OnlineMatch.decoded(from: saved))
        guard let seat = host.match.state.decider else { break }
        moves += 1
        precondition(moves < 100_000, "online game \(seed) is stuck")
        let view = host.view(for: seat)
        #expect(view.state.players.indices.allSatisfy { $0 == seat || view.state.players[$0].mission == nil })

        // Now and then another hive sets a watch from its own phone.
        if chooser.int(below: 3) == 0 {
            let other = (seat + 1 + chooser.int(below: players - 1)) % players
            let options = engine.watchOptions(for: other, in: engine.view(host.match.state, for: other))
            if !options.isEmpty { book[other] = [options[chooser.int(below: options.count)]] }
        }

        if chooser.int(below: 40) == 0 {
            now = view.deadline!
            do { let late = host.passIfLate(now: now); #expect(late) }
        } else {
            let action = randomAction(engine, view.state, seat, &chooser)
            let move = SeatMove(seat: seat, action: action, move: view.moves)
            if case .watches(let w) = action {
                // A watch goes to the watch server, not into the match.
                #expect(rejection(host, move, from: seat) == .engine(.illegal(action)))
                book[seat] = WatchStack(w)
                continue
            }
            if chooser.int(below: 25) == 0 {
                #expect(rejection(host, move, from: (seat + 1) % players) == .notYourSeat)
            }
            now = now.addingTimeInterval(Double(chooser.int(below: 600)))
            let reachable = chooser.int(below: 20) != 0
            let expected = host.firesIf(move, watches: book)
            let fires = try host.receive(move, from: seat, now: now, watches: reachable ? book : nil)
            if reachable {
                #expect(fires == expected)
                // The server marks the ones that went off as used.
                for f in fires {
                    #expect(f.seat != seat && book[f.seat].list.contains(f.watch))
                    book[f.seat] = book[f.seat].removingOne(f.watch)
                }
                fired += fires.count
                #expect(host.match.state.watches == book)
            } else {
                #expect(fires.isEmpty)
            }
            #expect(rejection(host, move, from: seat) == (host.match.isFinished ? .finished : .stale))
        }
        checkInvariants(engine, host.match.state, seed: seed)
        #expect(!host.match.state.phase.isFollowing)
        saved = try host.match.encoded()
        #expect(saved.count < 64_000)
    }
    #expect(fired > 0 || moves < 50, "seed \(seed): no watch went off in \(moves) moves")
    return try OnlineMatch.decoded(from: saved)
}

@Test(arguments: 2...4)
func randomOnlineGamesAlwaysFinish(players: Int) throws {
    let engine = Engine(cards: cardSet)
    for seed in TestDepth.seeds(100) {
        let match = try playOnlineGame(engine, players: players, seed: seed &+ UInt64(players) * 70_000)
        guard let result = match.state.result else { Issue.record("seed \(seed) never ended"); return }
        #expect(!result.winners.isEmpty)
        let s = match.state
        let reachedTarget = s.firstToTarget != nil   // a met mission can count, then stop being met
        #expect(reachedTarget || (s.table.isEmpty && s.deck.isEmpty), "seed \(seed) ended early")
    }
}

@Test func matchDataFitsInGameCenter() throws {
    let engine = Engine(cards: cardSet)
    var match = OnlineHost.newMatch(engine: engine, hives: Array(hiveIDs.prefix(5)),
                                    names: (1...5).map { "Player \($0)" }, seed: 1, now: t0)
    match.state = playRandomGame(engine, players: 5, seed: 12)
    match.recent = Array(repeating: SeatMove(seat: 0, action: .useDie(0, .fly(bee: 0, to: .track(1), power: nil)), move: 1),
                         count: OnlineMatch.recentKept)
    match.unwatched = Array(0..<50)
    let data = try match.encoded()
    #expect(data.count < 16_000, "\(data.count) bytes")
    #expect(try OnlineMatch.decoded(from: data) == match)
}

@Test func aGameSavedByANewerAppIsRefused() throws {
    let engine = Engine(cards: cardSet)
    var match = newTestMatch(engine)
    match.version = OnlineMatch.currentVersion + 1
    #expect(throws: OnlineError.newerVersion) { try OnlineMatch.decoded(from: match.encoded()) }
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

@Test func everyoneStillInMustAgreeToEndEarly() throws {
    let engine = Engine(cards: cardSet)
    let vote = EndVote(proposer: 0, agreed: [0, 1])
    #expect(!vote.passes(stillIn: [0, 1, 2]))
    // Seat 2 left: that's everyone still in.
    #expect(vote.passes(stillIn: [0, 1]))
    var host = OnlineHost(engine: engine, match: newTestMatch(engine))
    host.endEarly()
    #expect(host.match.isFinished && host.match.deadline == nil)
    #expect(rejection(host, SeatMove(seat: 0, action: .keepMission(0), move: 0), from: 0) == .finished)
    do { let r = host.passIfLate(now: t0.addingTimeInterval(1_000_000)); #expect(!r) }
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

// MARK: - Moved to a new match, so someone who left can get back in

@Test func aGameThatNeverMovedKeepsTheMatchsOrder() {
    let m = newTestMatch(Engine(cards: cardSet))
    #expect(m.places(of: ["a", nil, "c"]) == [0, 1, 2])
}

@Test func aMovedGameFindsEachSeatByPlayer() throws {
    var m = newTestMatch(Engine(cards: cardSet))
    m.seatPlayers = ["ann", "bob", "cy"]
    m.reopened = [2]
    // Bob made the code; Cy (who left) and Ann haven't joined yet.
    #expect(m.places(of: ["bob", nil, nil]) == [nil, 0, nil])
    // Cy came back on another Game Center account: the reopened seat is theirs, not Ann's.
    #expect(m.places(of: ["bob", "cy2", nil]) == [nil, 0, 1])
    #expect(m.places(of: ["bob", "cy2", "ann"]) == [2, 0, 1])
    // On the same account, in any order.
    #expect(m.places(of: ["bob", "ann", "cy"]) == [1, 0, 2])
    // A stranger with the code can't take a seat that wasn't reopened.
    #expect(m.places(of: ["bob", "cy", "zed"]) == [nil, 0, 1])
    // Encoded and back.
    let back = try OnlineMatch.decoded(from: m.encoded())
    #expect(back.seatPlayers == m.seatPlayers && back.reopened == [2])
}
