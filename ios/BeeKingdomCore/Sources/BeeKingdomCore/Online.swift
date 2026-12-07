import Foundation

// Online play: each player on their own phone.
//
// The phone holding the game (the host) runs the engine and rolls the dice; the others send their
// choices as `SeatMove`s and get back a `SeatView` with the other players' missions hidden. With
// Game Center's turn-based matches the host is whoever's decision it is, so the host moves from
// phone to phone with the game: any phone can become the host from the last saved `OnlineMatch`.
//
// Following online is picked when the game is started. After each die (the table rule): the game
// goes to each other phone after every die the active player uses, which can mean many hand-offs
// a turn. After the turn: the active player plays their whole turn first, then each other player,
// in seat order after them, decides on all of that turn's dice in one go (die by die, seeing each
// result), before the next player's turn starts. See bees/PLAN.md, Phase 4.

/// One die the active player used this turn, for the others to follow after the turn.
public struct FollowOffer: Codable, Hashable, Sendable {
    public var face: Face
    /// Pollen to follow it (2 against Sunflower Field, 0 after Orange Grove).
    public var cost: Int
}

/// An online game's following state.
public struct OnlineFollows: Codable, Hashable, Sendable {
    /// Follows come after each die, as at the table. Nil in games started before this was a
    /// choice, which follow after the turn.
    public var eachDie: Bool? = nil
    /// The dice the active player has used this turn, in order.
    public var offers: [FollowOffer] = []
    /// Seats still to decide after the turn, the one deciding first.
    public var followers: [Int] = []
    /// Which offer the first follower is deciding on.
    public var offer = 0
    /// Lily of the Valley and Crocus Hollow used this turn: they pay out once the follows are in.
    public var perFollower: [Resource] = []

    public init(eachDie: Bool) { self.eachDie = eachDie }

    /// The others decide after the turn, on all of its dice at once.
    public var afterTurn: Bool { eachDie != true }

    /// Ready for the next turn, keeping the game's follow rule.
    func cleared() -> OnlineFollows { OnlineFollows(eachDie: eachDie ?? false) }
}

extension GameState {
    /// An online game whose follows wait for the end of the turn.
    var followsAfterTurn: Bool { online?.afterTurn ?? false }
}

extension Engine {
    /// A new online game: like `newGame`, with following after each die or after the turn.
    /// With `watches`, nobody is asked to follow at all (see Watch.swift), so `followEachDie` is ignored.
    public func newOnlineGame(hives: [String], seed: UInt64, followEachDie: Bool, watches: Bool = false) -> GameState {
        var s = newGame(hives: hives, seed: seed, watches: watches)
        // Watch games never stop to follow, so nothing waits for the end of the turn.
        s.online = OnlineFollows(eachDie: watches || followEachDie)
        return s
    }

    /// The active player ended their turn: the others follow its dice, in seat order after them.
    func beginOnlineFollows(_ s: inout GameState) {
        let n = s.players.count
        s.online!.followers = (1..<n).map { (s.active + $0) % n }.filter { !s.players[$0].isNest }
        s.online!.offer = 0
        advanceOnlineFollows(&s)
    }

    /// The follower answered the offer they were on: on to their next one.
    func nextOnlineFollow(_ s: inout GameState) {
        s.online!.offer += 1
        advanceOnlineFollows(&s)
    }

    /// Finds the next follower and die they can follow (enough Pollen and something it would do),
    /// skipping the rest; when there's none, the follows are done and the next turn starts.
    private func advanceOnlineFollows(_ s: inout GameState) {
        while let seat = s.online!.followers.first {
            while s.online!.offer < s.online!.offers.count {
                let offer = s.online!.offers[s.online!.offer]
                if s.players[seat].pollen >= offer.cost
                    && !followEffects(offer.face, seat: seat, cost: offer.cost, in: s).isEmpty {
                    s.phase = .following(face: offer.face, queue: [seat], cost: offer.cost)
                    return
                }
                s.online!.offer += 1
            }
            s.online!.followers.removeFirst()
            s.online!.offer = 0
        }
        // Everyone has decided: Lily of the Valley and Crocus Hollow pay out, then the next turn.
        let active = s.active
        for r in s.online!.perFollower { gain(s.followedBy.count, r, seat: active, in: &s) }
        if !s.online!.perFollower.isEmpty { checkTarget(&s, actor: active) }
        s.online = s.online!.cleared()
        s.phase = .playing
        endTurn(&s)
    }

    /// What happens when `seat` doesn't answer in time: they keep their first mission, end their
    /// turn as it stands, or pass on the follow.
    public func defaultAction(in s: GameState) -> Action? {
        switch s.phase {
        case .choosingMission: .keepMission(0)
        case .playing: .endTurn
        case .following: .pass
        case .waspDie: .letWaspGo
        case .over: nil
        }
    }

    /// The game as `seat` may see it: the other players' missions (and mission choices) are hidden
    /// until the game is over, and so are the deck's order and the dice to come. Only for showing
    /// and for working out choices: the host applies moves to the full state.
    public func view(_ s: GameState, for seat: Int) -> GameState {
        var v = s
        if !s.isOver {
            for i in v.players.indices where i != seat {
                v.players[i].mission = nil
                v.players[i].missionChoices = []
            }
        }
        v.deck.sort()
        v.rng = SeededRandom(seed: 0)
        return v
    }
}

// MARK: - Host and messages

/// A choice sent from a phone to the host. `move` is how many moves the sender had seen, so a
/// choice made on an old state is turned down instead of applied twice.
public struct SeatMove: Codable, Hashable, Sendable {
    public var seat: Int
    public var action: Action
    public var move: Int

    public init(seat: Int, action: Action, move: Int) {
        self.seat = seat
        self.action = action
        self.move = move
    }
}

/// What the host sends one phone: the game as that seat may see it.
public struct SeatView: Codable, Hashable, Sendable {
    public var seat: Int
    public var state: GameState
    public var moves: Int
    public var names: [String]
    /// The latest moves, oldest first, for showing what the others did.
    public var recent: [SeatMove]
    /// When the current decision has to be made by, after which the host passes for that player.
    public var deadline: Date?
}

/// Everything about an online game, saved with the match (Game Center keeps it between phones).
public struct OnlineMatch: Codable, Hashable, Sendable {
    public static let currentVersion = 1
    /// Longest a follow decision may wait before it counts as a pass.
    public static let followLimit: TimeInterval = 5 * 60 * 60
    /// Longest a turn (or a mission choice) may wait before it's ended for that player.
    public static let turnLimit: TimeInterval = 24 * 60 * 60

    public var version = OnlineMatch.currentVersion
    public var state: GameState
    /// Moves applied so far.
    public var moves = 0
    /// Player names by seat.
    public var names: [String]
    /// The last moves (up to `recentKept`), oldest first.
    public var recent: [SeatMove] = []
    /// When the current decider's decision began.
    public var since: Date
    /// Decisions each seat let run out.
    public var timeouts: [Int]
    /// The code the others join with, while seats are open (shown on the table).
    public var joinCode: String? = nil
    /// Shorter time limits, for testing (nil: `followLimit` and `turnLimit`).
    public var followSeconds: TimeInterval? = nil
    public var turnSeconds: TimeInterval? = nil
    /// Someone asked to end the game early, and who has agreed so far.
    public var endVote: EndVote? = nil
    /// Everyone agreed to end the game early: it's over with no winner. (Optional so games saved
    /// before this still load.)
    public var endedEarly: Bool? = nil

    public var isEndedEarly: Bool { endedEarly == true }

    /// Side moves (watch changes sent from a phone that isn't holding the game) already applied,
    /// newest last, so one that arrives twice is applied once. (Optional so older games load.)
    public var appliedSideMoves: [String]? = nil
    static let sideMovesKept = 100

    public static let recentKept = 40

    public init(state: GameState, names: [String], now: Date) {
        self.state = state
        self.names = names
        self.since = now
        self.timeouts = Array(repeating: 0, count: state.players.count)
    }

    /// When the current decision runs out.
    public var deadline: Date? {
        guard !state.isOver, !isEndedEarly else { return nil }
        if case .following = state.phase { return since.addingTimeInterval(followSeconds ?? Self.followLimit) }
        return since.addingTimeInterval(turnSeconds ?? Self.turnLimit)
    }

    /// Small enough for Game Center's match data (64 KB): JSON, compressed.
    public func encoded() throws -> Data {
        let json = try JSONEncoder().encode(self)
        return try (json as NSData).compressed(using: .lzfse) as Data
    }

    public static func decoded(from data: Data) throws -> OnlineMatch {
        let json = try (data as NSData).decompressed(using: .lzfse) as Data
        return try JSONDecoder().decode(OnlineMatch.self, from: json)
    }
}

/// A proposal to end an online game early. It ends when every player still in the game agrees;
/// one "keep playing" drops it. Only the phone holding the game can save, so each player answers
/// the next time the game comes to them.
public struct EndVote: Codable, Hashable, Sendable {
    public var proposer: Int
    /// Seats that agreed, the proposer first.
    public var agreed: [Int]
}

public enum OnlineError: Error, Equatable, Sendable {
    /// A phone tried to act for a seat that isn't its own.
    case notYourSeat
    /// The move was made on an older state than the host's.
    case stale
    /// The engine turned it down (not their decision, or not a legal move).
    case engine(EngineError)
    /// Everyone agreed to end the game early.
    case endedEarly
}

/// The phone running the game. Checks that each move comes from the phone of the seat it's for,
/// that it's that seat's decision, and that it's legal, then applies it.
public struct OnlineHost: Sendable {
    public let engine: Engine
    public private(set) var match: OnlineMatch

    public init(engine: Engine, match: OnlineMatch) {
        self.engine = engine
        self.match = match
    }

    /// Starts a new online game.
    public static func newMatch(engine: Engine, hives: [String], names: [String], seed: UInt64,
                                followEachDie: Bool, watches: Bool = false, now: Date) -> OnlineMatch {
        OnlineMatch(state: engine.newOnlineGame(hives: hives, seed: seed, followEachDie: followEachDie, watches: watches),
                    names: names, now: now)
    }

    /// Applies a move sent by the phone playing seat `sender`.
    public mutating func receive(_ m: SeatMove, from sender: Int, now: Date) throws {
        guard m.seat == sender else { throw OnlineError.notYourSeat }
        guard !match.isEndedEarly else { throw OnlineError.endedEarly }
        guard m.move == match.moves else { throw OnlineError.stale }
        try apply(m, now: now)
    }

    /// Applies a side move: a watch change sent from `sender`'s phone while another phone holds
    /// the game (Game Center's exchanges). Only watch changes can come this way; they need no
    /// turn and wait for no one. `id` is the exchange's, so the same one is never applied twice.
    /// Returns false if it was already applied.
    @discardableResult
    public mutating func receiveSide(_ m: SeatMove, from sender: Int, id: String, now: Date) throws -> Bool {
        guard m.seat == sender else { throw OnlineError.notYourSeat }
        guard !match.isEndedEarly else { throw OnlineError.endedEarly }
        guard m.action.isWatch else { throw OnlineError.engine(.illegal(m.action)) }
        if match.appliedSideMoves?.contains(id) == true { return false }
        do {
            match.state = try engine.apply(m.action, by: m.seat, to: match.state)
        } catch let e as EngineError {
            throw OnlineError.engine(e)
        }
        let applied = SeatMove(seat: m.seat, action: m.action, move: match.moves)
        match.moves += 1
        match.recent.append(applied)
        if match.recent.count > OnlineMatch.recentKept { match.recent.removeFirst(match.recent.count - OnlineMatch.recentKept) }
        var ids = (match.appliedSideMoves ?? []) + [id]
        if ids.count > OnlineMatch.sideMovesKept { ids.removeFirst(ids.count - OnlineMatch.sideMovesKept) }
        match.appliedSideMoves = ids
        return true
    }

    /// If the current decision has run out, makes it for that player (see `Engine.defaultAction`).
    /// Returns whether it did.
    @discardableResult
    public mutating func passIfLate(now: Date) -> Bool {
        guard !match.isEndedEarly, let deadline = match.deadline, now >= deadline,
              let seat = match.state.decider, let action = engine.defaultAction(in: match.state) else { return false }
        match.timeouts[seat] += 1
        try? apply(SeatMove(seat: seat, action: action, move: match.moves), now: now)
        return true
    }

    private mutating func apply(_ m: SeatMove, now: Date) throws {
        let before = match.state.clockKey
        do {
            match.state = try engine.apply(m.action, by: m.seat, to: match.state)
        } catch let e as EngineError {
            throw OnlineError.engine(e)
        }
        match.moves += 1
        match.recent.append(m)
        if match.recent.count > OnlineMatch.recentKept { match.recent.removeFirst(match.recent.count - OnlineMatch.recentKept) }
        // A new decision gets a fresh clock: a new seat, a new turn, or a follow after a turn.
        // A follower's several dice share one clock, and so do the moves of one turn.
        if match.state.clockKey != before { match.since = now }
    }

    // MARK: Ending early

    /// `seat` asks the others to end the game early. `stillIn`: the seats still playing (not left).
    public mutating func proposeEnd(by seat: Int, stillIn: [Int]) {
        guard !match.state.isOver, !match.isEndedEarly, match.endVote == nil else { return }
        match.endVote = EndVote(proposer: seat, agreed: [seat])
        checkEndVote(stillIn: stillIn)
    }

    /// `seat` answers the proposal: agreeing adds them, and ends the game once everyone still in
    /// has agreed; keep playing drops the proposal.
    public mutating func answerEnd(by seat: Int, agree: Bool, stillIn: [Int]) {
        guard var vote = match.endVote else { return }
        guard agree else { match.endVote = nil; return }
        if !vote.agreed.contains(seat) { vote.agreed.append(seat) }
        match.endVote = vote
        checkEndVote(stillIn: stillIn)
    }

    /// Ends the game if everyone still in has agreed (players who left don't hold it up).
    public mutating func checkEndVote(stillIn: [Int]) {
        guard let vote = match.endVote, stillIn.allSatisfy(vote.agreed.contains) else { return }
        match.endVote = nil
        match.endedEarly = true
    }

    /// Whether `seat` has a proposal to end the game waiting for their answer.
    public func endVoteWaits(on seat: Int) -> Bool {
        guard let vote = match.endVote else { return false }
        return !vote.agreed.contains(seat)
    }

    /// What the phone playing `seat` gets to see.
    public func view(for seat: Int) -> SeatView {
        SeatView(seat: seat, state: engine.view(match.state, for: seat), moves: match.moves,
                 names: match.names, recent: match.recent, deadline: match.deadline)
    }
}

extension GameState {
    /// Changes when a new decision starts (for the time limits).
    var clockKey: [Int] { [decider ?? -1, phase.isFollowing ? 1 : 0, turn, isMissionChoice ? 1 : 0] }
    var isMissionChoice: Bool { if case .choosingMission = phase { true } else { false } }
}

extension Phase {
    public var isFollowing: Bool { if case .following = self { true } else { false } }
}
