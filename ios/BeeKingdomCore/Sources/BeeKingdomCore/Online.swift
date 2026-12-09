import Foundation

// Online play: each player on their own phone.
//
// What travels between phones is an ordered log, kept by the server (`worker/bees.js`): the
// game's start (seats, hives, names, the dice seed, the follow rule) and then one small entry per
// thing a player did: a decision, a watch change, a pass for someone whose time ran out, a vote
// to end early, leaving. The server numbers the entries and stamps the time; it knows nothing of
// the rules. Every phone replays the same log through the same engine (`OnlineTable`), so every
// phone works out the same game, dice included (they come from the seed). No phone "holds" the
// game, and anyone can post at any time: a watch change in the middle of someone else's turn is
// just another entry.
//
// An entry that doesn't fit the game when it's replayed (made on an old state, not that seat's
// decision, not legal) is skipped, the same way on every phone. Decisions carry `at`, the number
// of decisions made before them, so one sent twice, or overtaken by a pass for lateness, is
// skipped rather than applied to a game it wasn't meant for.
//
// Every phone has the seed, so the others' missions could in principle be worked out on any
// phone; the app only ever shows a seat's own (`Engine.view`).
//
// Following online is picked when the game is started. After each die (the table rule): the
// others decide after every die the active player uses. After the turn: the active player plays
// their whole turn first, then each other player, in seat order after them, decides on all of
// that turn's dice in one go (die by die, seeing each result), before the next player's turn
// starts. Or watches (Watch.swift): nobody is asked at all. See bees/PLAN.md, Phase 4.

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

// MARK: - The log

/// One move, for showing what happened. `move` counts every move applied (watch changes
/// included), so the app can tell which ones it hasn't shown yet.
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

/// One player's place at an online table.
public struct OnlineSeat: Codable, Hashable, Sendable {
    public var name: String
    public var hive: String
    /// Their Game Center player (teamPlayerID), once their phone has proved it: for inviting
    /// them again. Not part of the game.
    public var player: String?

    public init(name: String, hive: String, player: String? = nil) {
        self.name = name
        self.hive = hive
        self.player = player
    }
}

/// How an online game starts: everything every phone needs to set up the same game.
public struct OnlineSetup: Codable, Hashable, Sendable {
    /// Longest a follow decision may wait before it counts as a pass.
    public static let followLimit: TimeInterval = 5 * 60 * 60
    /// Longest a turn (or a mission choice) may wait before it's ended for that player.
    public static let turnLimit: TimeInterval = 24 * 60 * 60

    public var seats: [OnlineSeat]
    public var seed: UInt64
    public var followEachDie: Bool
    public var watches: Bool
    /// When the last seat filled and the game began (the server's clock).
    public var started: Date
    /// Shorter time limits, for testing (nil: `followLimit` and `turnLimit`).
    public var followSeconds: TimeInterval?
    public var turnSeconds: TimeInterval?

    public init(seats: [OnlineSeat], seed: UInt64, followEachDie: Bool, watches: Bool, started: Date,
                followSeconds: TimeInterval? = nil, turnSeconds: TimeInterval? = nil) {
        self.seats = seats
        self.seed = seed
        self.followEachDie = followEachDie
        self.watches = watches
        self.started = started
        self.followSeconds = followSeconds
        self.turnSeconds = turnSeconds
    }
}

/// What a phone posts to the log.
public enum OnlinePost: Codable, Hashable, Sendable {
    /// A decision, or a watch change. `at`: how many decisions had been made when it was chosen
    /// (watch changes ignore it: they wait for no one and can come at any time).
    case action(Action, at: Int)
    /// The decider's time ran out: decide for them (`Engine.defaultAction`). Any phone may post
    /// it; it counts only if the deadline had passed by the server's clock.
    case timeout(at: Int)
    /// Ask to end the game early (or agree to it, if someone already asked), or keep playing.
    case endVote(agree: Bool)
    /// The poster leaves for good: from now on their decisions are made for them at once.
    case leave
}

/// One entry of the log, as the server keeps it.
public struct OnlineEntry: Codable, Hashable, Sendable {
    /// Its place in the log, from 1.
    public var seq: Int
    /// The seat of the phone that posted it (the server checks the phone's seat key).
    public var seat: Int
    /// When the server took it.
    public var time: Date
    /// Made by the posting phone, so a post retried after a lost answer is kept once.
    public var id: String
    public var post: OnlinePost

    public init(seq: Int, seat: Int, time: Date, id: String, post: OnlinePost) {
        self.seq = seq
        self.seat = seat
        self.time = time
        self.id = id
        self.post = post
    }
}

/// A proposal to end an online game early. It ends when every player still in the game agrees;
/// one "keep playing" drops it.
public struct EndVote: Codable, Hashable, Sendable {
    public var proposer: Int
    /// Seats that agreed, the proposer first.
    public var agreed: [Int]
}

/// What the app shows one phone: the game as that seat may see it.
public struct SeatView: Codable, Hashable, Sendable {
    public var seat: Int
    public var state: GameState
    /// Moves applied so far, watch changes included.
    public var moves: Int
    public var names: [String]
    /// The latest moves, oldest first, for showing what the others did.
    public var recent: [SeatMove]
    /// When the current decision has to be made by, after which it's made for that player.
    public var deadline: Date?
}

/// An online game worked out from its log. Every phone builds one from the setup and applies the
/// entries in order, and gets the same game.
public struct OnlineTable: Sendable {
    public let engine: Engine
    public let setup: OnlineSetup
    public private(set) var state: GameState
    /// Decisions made so far (what `OnlinePost.action`'s `at` counts): moves for the decider,
    /// passes for lateness and for players who left. Watch changes don't count.
    public private(set) var decisions = 0
    /// Every move applied, watch changes included.
    public private(set) var moves = 0
    /// The last entry applied (or skipped).
    public private(set) var seq = 0
    /// When the current decider's decision began.
    public private(set) var since: Date
    public private(set) var endVote: EndVote?
    /// Everyone still in agreed to end the game early: it's over with no winner.
    public private(set) var endedEarly = false
    /// Seats whose players left.
    public private(set) var left: Set<Int> = []
    /// Decisions each seat let run out.
    public private(set) var timeouts: [Int]
    /// The last moves (up to `recentKept`), oldest first.
    public private(set) var recent: [SeatMove] = []
    /// When each seat last posted something.
    public private(set) var lastSeen: [Date?]
    public static let recentKept = 40

    public init(engine: Engine, setup: OnlineSetup) {
        self.engine = engine
        self.setup = setup
        state = engine.newOnlineGame(hives: setup.seats.map(\.hive), seed: setup.seed,
                                     followEachDie: setup.followEachDie, watches: setup.watches)
        since = setup.started
        timeouts = Array(repeating: 0, count: setup.seats.count)
        lastSeen = Array(repeating: nil, count: setup.seats.count)
    }

    public var names: [String] { setup.seats.map(\.name) }
    public var isFinished: Bool { state.isOver || endedEarly }
    /// The seats still playing: a player who left doesn't hold up a vote to end the game.
    public var stillIn: [Int] { setup.seats.indices.filter { !left.contains($0) } }

    /// When the current decision runs out.
    public var deadline: Date? {
        guard !isFinished, let d = state.decider, !left.contains(d) else { return nil }
        if state.phase.isFollowing { return since.addingTimeInterval(setup.followSeconds ?? OnlineSetup.followLimit) }
        return since.addingTimeInterval(setup.turnSeconds ?? OnlineSetup.turnLimit)
    }

    /// Applies one entry of the log. Entries must come in order; one already applied is ignored.
    /// Returns whether it changed the game (false: skipped, as on every phone).
    @discardableResult
    public mutating func apply(_ e: OnlineEntry) -> Bool {
        guard e.seq > seq else { return false }
        seq = e.seq
        guard setup.seats.indices.contains(e.seat) else { return false }
        lastSeen[e.seat] = e.time
        guard !isFinished else { return false }
        var changed = false
        switch e.post {
        case .action(let action, let at):
            if action.isWatch {
                // Watches change at any time and don't wait for anyone.
                guard let next = try? engine.apply(action, by: e.seat, to: state) else { return false }
                state = next
                note(SeatMove(seat: e.seat, action: action, move: moves))
                changed = true
            } else {
                guard at == decisions, state.decider == e.seat, !left.contains(e.seat) else { return false }
                changed = decide(action, by: e.seat, at: e.time)
            }
        case .timeout(let at):
            guard at == decisions, let d = state.decider, let deadline, e.time >= deadline,
                  let action = engine.defaultAction(in: state) else { return false }
            changed = decide(action, by: d, at: e.time)
            if changed { timeouts[d] += 1 }
        case .endVote(let agree):
            guard !left.contains(e.seat) else { return false }
            if var vote = endVote {
                if !agree { endVote = nil }
                else if !vote.agreed.contains(e.seat) { vote.agreed.append(e.seat); endVote = vote }
                else { return false }
            } else {
                guard agree else { return false }
                endVote = EndVote(proposer: e.seat, agreed: [e.seat])
            }
            changed = true
        case .leave:
            guard !left.contains(e.seat) else { return false }
            left.insert(e.seat)
            changed = true
        }
        checkEndVote()
        passForThoseWhoLeft(at: e.time)
        return changed
    }

    /// Applies a decision and starts the clock again if a new decision begins: a new seat, a new
    /// turn, or a follow after a turn. A follower's several dice share one clock, and so do the
    /// moves of one turn.
    private mutating func decide(_ action: Action, by seat: Int, at time: Date) -> Bool {
        let before = state.clockKey
        guard let next = try? engine.apply(action, by: seat, to: state) else { return false }
        state = next
        decisions += 1
        note(SeatMove(seat: seat, action: action, move: moves))
        if state.clockKey != before { since = time }
        return true
    }

    private mutating func note(_ m: SeatMove) {
        moves += 1
        recent.append(m)
        if recent.count > Self.recentKept { recent.removeFirst(recent.count - Self.recentKept) }
    }

    /// A player who left is decided for at once, every time it's their decision.
    private mutating func passForThoseWhoLeft(at time: Date) {
        for _ in 0..<10_000 {
            guard !isFinished, let d = state.decider, left.contains(d),
                  let action = engine.defaultAction(in: state), decide(action, by: d, at: time) else { return }
        }
    }

    /// Ends the game if everyone still in has agreed (players who left don't hold it up).
    private mutating func checkEndVote() {
        guard let vote = endVote, stillIn.allSatisfy(vote.agreed.contains) else { return }
        endVote = nil
        endedEarly = true
    }

    /// Whether `seat` has a proposal to end the game waiting for their answer.
    public func endVoteWaits(on seat: Int) -> Bool {
        guard let vote = endVote, !left.contains(seat) else { return false }
        return !vote.agreed.contains(seat)
    }

    /// The decider's time has run out by `now` (a phone's clock: the server's stamp decides).
    public func isLate(now: Date) -> Bool {
        guard let deadline else { return false }
        return now >= deadline
    }

    /// What the phone playing `seat` gets to see.
    public func view(for seat: Int) -> SeatView {
        SeatView(seat: seat, state: engine.view(state, for: seat), moves: moves,
                 names: names, recent: recent, deadline: deadline)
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
