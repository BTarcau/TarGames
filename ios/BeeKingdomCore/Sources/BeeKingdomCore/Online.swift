import Foundation

// Online play: each player on their own phone.
//
// Turns travel through Game Center's turn-based matches. Whoever's decision it is holds the game:
// their phone applies the move to the full game (`OnlineHost`), saves it with the match
// (`OnlineMatch`, compressed) and hands Game Center's turn to the next decider. Only that phone
// ever writes the match.
//
// Online games follow with watches (Watch.swift), and the watches live on our own server
// (`worker/bees.js`), not in the match: anyone can set or change theirs at any time, from any
// phone, without touching the match. Before a die is used, the phone holding the game puts the
// server's watches into the game (`receive(_:from:now:watches:)`); the watches that go off are
// used up, and the server is told, which marks them used and tells their owners. If the server
// can't be reached, the die is used with no watches going off.
//
// Pass-and-play and solo games don't use any of this. The engine's after-the-turn following
// (`OnlineFollows`) is kept for games and tests from before online play went watch-only.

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
        // Online, a watch is used up when it goes off: its owner sets another.
        if watches { s.watchesUsedUp = true }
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

/// A move, for showing what happened. `move` is how many moves had been made before it.
public struct SeatMove: Codable, Hashable, Sendable {
    public var seat: Int
    public var action: Action
    public var move: Int
    /// Why the game made this move for the player (nil: they made it themselves, or it was
    /// saved by an app from before skips were marked).
    public var skipped: Skip?

    public enum Skip: String, Codable, Hashable, Sendable {
        /// Their time ran out.
        case late
        /// They left the game.
        case left
    }

    public init(seat: Int, action: Action, move: Int, skipped: Skip? = nil) {
        self.seat = seat
        self.action = action
        self.move = move
        self.skipped = skipped
    }
}

/// What the app shows one phone: the game as that seat may see it.
public struct SeatView: Codable, Hashable, Sendable {
    public var seat: Int
    public var state: GameState
    public var moves: Int
    public var names: [String]
    /// The latest moves, oldest first, for showing what the others did.
    public var recent: [SeatMove]
    /// When the current decision has to be made by, after which it's made for that player.
    public var deadline: Date?
}

/// Everything about an online game, saved with the Game Center match.
public struct OnlineMatch: Codable, Hashable, Sendable {
    /// 2: watch games, with the watches on our server.
    public static let currentVersion = 2
    /// Longest a follow decision may wait before it counts as a pass (games from before watches).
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
    /// Everyone agreed to end the game early (the vote is kept on the server): it's over with no winner.
    public var endedEarly: Bool? = nil
    /// Moves (counted as `moves` was before them) made while the watch server couldn't be
    /// reached, so no watches went off for them.
    public var unwatched: [Int]? = nil
    /// A game moved to a new match so someone who left could get back in (Game Center never lets
    /// a player who quit back into the same match): each seat's player ID there, since the new
    /// match lists its players in the order they joined, not by seat.
    public var seatPlayers: [String?]? = nil
    /// Seats of the moved game that whoever joins with the code may take, whatever their player ID
    /// (the players who had left).
    public var reopened: [Int]? = nil
    /// This game carries on in a new match, joined with this code: nobody plays this one any more.
    public var movedTo: String? = nil

    /// Whether this copy is `older` with more moves on top: its latest move is among ours. A copy
    /// with more moves that went another way (another phone's moves Game Center has since replaced)
    /// doesn't count.
    public func continues(_ older: OnlineMatch) -> Bool {
        guard moves > older.moves else { return false }
        guard let last = older.recent.last else { return older.moves == 0 }
        return recent.contains(last)
    }

    public var isEndedEarly: Bool { endedEarly == true }
    public var isFinished: Bool { state.isOver || isEndedEarly }

    public static let recentKept = 40

    /// Where each seat's player is in a match's list of `players` (their IDs, in the match's
    /// order; nil for a seat nobody has taken yet). A game that never moved keeps the match's
    /// order. A moved one finds each seat's player by ID; anyone else who joined takes the
    /// reopened seats, in the order they're listed, so every phone works out the same seats.
    public func places(of players: [String?]) -> [Int?] {
        guard let seats = seatPlayers, seats.count == players.count else { return players.indices.map { $0 } }
        var place = [Int?](repeating: nil, count: seats.count)
        var taken = Set<Int>()
        for (seat, id) in seats.enumerated() {
            guard let id, let i = players.indices.first(where: { players[$0] == id && !taken.contains($0) }) else { continue }
            place[seat] = i
            taken.insert(i)
        }
        var free = (reopened ?? []).filter { seats.indices.contains($0) && place[$0] == nil }
        for i in players.indices where players[i] != nil && !taken.contains(i) && !free.isEmpty {
            place[free.removeFirst()] = i
        }
        return place
    }

    public init(state: GameState, names: [String], now: Date) {
        self.state = state
        self.names = names
        self.since = now
        self.timeouts = Array(repeating: 0, count: state.players.count)
    }

    /// When the current decision runs out.
    public var deadline: Date? {
        guard !isFinished else { return nil }
        if case .following = state.phase { return since.addingTimeInterval(followSeconds ?? Self.followLimit) }
        return since.addingTimeInterval(turnSeconds ?? Self.turnLimit)
    }

    /// Small enough for Game Center's match data (64 KB): JSON, compressed.
    public func encoded() throws -> Data {
        let json = try JSONEncoder().encode(self)
        return try (json as NSData).compressed(using: .lzfse) as Data
    }

    /// Match data saved by an app from before watches moved to the watch server (version 1, or
    /// not readable at all): such a game can't carry on.
    public static func isOlderThanWatchServer(_ data: Data) -> Bool {
        guard let json = try? (data as NSData).decompressed(using: .lzfse) as Data,
              let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return true }
        return ((object["version"] as? Int) ?? 0) < 2
    }

    public static func decoded(from data: Data) throws -> OnlineMatch {
        let json = try (data as NSData).decompressed(using: .lzfse) as Data
        // The version first, so a game from a newer app says so rather than failing to read.
        if let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
           let v = object["version"] as? Int, v > currentVersion { throw OnlineError.newerVersion }
        let m = try JSONDecoder().decode(OnlineMatch.self, from: json)
        guard m.version <= currentVersion else { throw OnlineError.newerVersion }
        return m
    }
}

/// A proposal to end an online game early. It ends when every player still in the game agrees;
/// one "keep playing" drops it. Kept on the watch server, so anyone can answer at any time.
public struct EndVote: Codable, Hashable, Sendable {
    public var proposer: Int
    /// Seats that agreed, the proposer first.
    public var agreed: [Int]

    public init(proposer: Int, agreed: [Int]) {
        self.proposer = proposer
        self.agreed = agreed
    }

    /// Everyone in `stillIn` has agreed.
    public func passes(stillIn: [Int]) -> Bool { stillIn.allSatisfy(agreed.contains) }
}

public enum OnlineError: Error, Equatable, Sendable {
    /// A phone tried to act for a seat that isn't its own.
    case notYourSeat
    /// The move was made on an older state than the host's.
    case stale
    /// The engine turned it down (not their decision, or not a legal move).
    case engine(EngineError)
    /// The game is over (or everyone agreed to end it).
    case finished
    /// Saved by a newer version of the app.
    case newerVersion
}

/// The phone holding the game. Checks that each move is that seat's decision and legal, then
/// applies it.
public struct OnlineHost: Sendable {
    public let engine: Engine
    public private(set) var match: OnlineMatch

    public init(engine: Engine, match: OnlineMatch) {
        self.engine = engine
        self.match = match
    }

    /// Starts a new online game: watches, used up when they go off.
    public static func newMatch(engine: Engine, hives: [String], names: [String], seed: UInt64, now: Date) -> OnlineMatch {
        OnlineMatch(state: engine.newOnlineGame(hives: hives, seed: seed, followEachDie: true, watches: true),
                    names: names, now: now)
    }

    /// Applies a move by the phone playing seat `sender`. `watches`: everyone's watch as the watch
    /// server has it now, put into the game before the move; nil when the server can't be
    /// reached, so no watch goes off. Returns the watches that went off.
    @discardableResult
    public mutating func receive(_ m: SeatMove, from sender: Int, now: Date, watches: [WatchStack]?) throws -> [WatchFire] {
        guard m.seat == sender else { throw OnlineError.notYourSeat }
        guard !match.isFinished else { throw OnlineError.finished }
        guard m.move == match.moves else { throw OnlineError.stale }
        // Watches are kept on the watch server, never in the match.
        guard !m.action.isWatch else { throw OnlineError.engine(.illegal(m.action)) }
        return try apply(m, now: now, watches: watches)
    }

    /// The watches that would go off if `m` were made now with `watches`, without making it.
    public func firesIf(_ m: SeatMove, watches: [WatchStack]) -> [WatchFire] {
        var copy = self
        return (try? copy.apply(m, now: match.since, watches: watches)) ?? []
    }

    /// If the current decision has run out, makes it for that player (see `Engine.defaultAction`).
    /// Returns whether it did. (Ending a turn or keeping a mission uses no die, so no watches.)
    @discardableResult
    public mutating func passIfLate(now: Date) -> Bool {
        guard !match.isFinished, let deadline = match.deadline, now >= deadline,
              let seat = match.state.decider, let action = engine.defaultAction(in: match.state) else { return false }
        match.timeouts[seat] += 1
        _ = try? apply(SeatMove(seat: seat, action: action, move: match.moves, skipped: .late), now: now, watches: match.state.watches)
        return true
    }

    /// Makes `seat`'s decision for them at once, as for a player who left. Returns whether it did.
    @discardableResult
    public mutating func passFor(_ seat: Int, now: Date) -> Bool {
        guard !match.isFinished, match.state.decider == seat, let action = engine.defaultAction(in: match.state) else { return false }
        _ = try? apply(SeatMove(seat: seat, action: action, move: match.moves, skipped: .left), now: now, watches: match.state.watches)
        return true
    }

    /// Everyone still in agreed (on the watch server) to end the game early.
    public mutating func endEarly() {
        guard !match.isFinished else { return }
        match.endedEarly = true
    }

    private mutating func apply(_ m: SeatMove, now: Date, watches: [WatchStack]?) throws -> [WatchFire] {
        let before = match.state
        var s = before
        if s.usesWatches {
            let n = s.players.count
            s.watches = watches.map { Array($0.prefix(n)) + Array(repeating: [], count: max(0, n - $0.count)) }
                ?? Array(repeating: [], count: n)
        }
        do {
            s = try engine.apply(m.action, by: m.seat, to: s)
        } catch let e as EngineError {
            throw OnlineError.engine(e)
        }
        var fires: [WatchFire] = []
        if case .useDie = m.action, let after = s.watchFires {
            fires = Array(after.dropFirst(before.watchFires?.count ?? 0))
        }
        if watches == nil, s.usesWatches {
            // Not checked with the server: the game keeps the watches it last knew of.
            s.watches = before.watches
            if case .useDie = m.action { match.unwatched = (match.unwatched ?? []) + [match.moves] }
        }
        match.state = s
        match.moves += 1
        match.recent.append(m)
        if match.recent.count > OnlineMatch.recentKept { match.recent.removeFirst(match.recent.count - OnlineMatch.recentKept) }
        // A new decision gets a fresh clock: a new seat, a new turn, or a follow after a turn.
        if s.clockKey != before.clockKey { match.since = now }
        return fires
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
