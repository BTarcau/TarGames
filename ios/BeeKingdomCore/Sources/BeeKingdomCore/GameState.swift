/// Everything about one game in progress. A plain value: the engine makes a new one for every
/// move, so it can be saved, sent to another phone, or kept for undo.
public struct GameState: Codable, Hashable, Sendable {
    public var players: [PlayerState]
    /// Meadow numbers face up on the table, ready to claim.
    public var table: [Int]
    /// Meadow numbers still to come, top of the deck last.
    public var deck: [Int]
    public var phase: Phase
    /// The seat whose turn it is.
    public var active: Int
    /// The active player's dice this turn.
    public var dice: [Die]
    /// The Honey Press works once a turn.
    public var pressUsed: Bool
    /// The active player has had this turn's free reroll. (Optional so games saved before
    /// rerolls had a free one still load.)
    public var freeRerollUsed: Bool? = nil
    /// Turns taken so far (1 on the first player's first turn).
    public var turn: Int
    /// Someone has reached the target score: the game ends when the round is finished.
    public var finalRound: Bool
    /// The first seat to reach the target score (for the First Light mission).
    public var firstToTarget: Int?
    /// Seats that have followed one of the active player's dice this turn.
    public var followedBy: [Int]
    /// Once-a-turn powers already used this turn, as seat × 100 + meadow number.
    public var onceUsed: [Int]
    public var result: GameResult?
    public var rng: SeededRandom
    /// Set in a solo game against the Paper Nest.
    public var solo: Solo? = nil
    /// Set in an online game (each player on their own phone), with how it follows.
    public var online: OnlineFollows? = nil
    /// Set in a game played with watch tokens: each seat's watches. See Watch.swift.
    public var watches: [WatchStack]? = nil
    /// The watches that went off this turn, oldest first (watch games only).
    public var watchFires: [WatchFire]? = nil
    /// Online and solo watch games: a watch is used up when it goes off (pass-and-play keeps it set).
    public var watchesUsedUp: Bool? = nil

    /// The seat that has to decide next, or nil when the game is over.
    public var decider: Int? {
        switch phase {
        case .choosingMission(let seat): seat
        case .playing: active
        case .following(_, let queue, _): queue.first
        case .waspDie: solo?.player
        case .over: nil
        }
    }

    public var isOver: Bool { phase == .over }
}

public enum Phase: Codable, Hashable, Sendable {
    /// Each player keeps one of the missions they were dealt, in seat order.
    case choosingMission(seat: Int)
    /// The active player is using dice.
    case playing
    /// The active player just used a die with this face; the seats in `queue` may each pay `cost`
    /// Pollen to copy it, first in the queue deciding first.
    case following(face: Face, queue: [Int], cost: Int)
    /// Solo: a wasp die has just been rolled. You may pay to make it roll again before it acts.
    case waspDie(die: Int)
    case over
}

public struct PlayerState: Codable, Hashable, Sendable {
    public var seat: Int
    /// Hive id from cards.json (amber, clover, …).
    public var hive: String
    /// Index into `CardSet.levels`, 0 = the first level.
    public var level: Int
    public var nectar: Int
    public var pollen: Int
    /// Where each worker bee is. Growing the hive adds bees at home.
    public var bees: [Spot]
    /// Meadow numbers claimed, in the order claimed.
    public var claimed: [Int]
    /// Mission indexes dealt (into `CardSet.missions`), until one is kept.
    public var missionChoices: [Int]
    public var mission: Int?
    public var stats: PlayerStats
    /// The Paper Nest's strength (an index into `PaperNest.strengths`); nil for a bee hive.
    public var nestStrength: Int? = nil

    public var isNest: Bool { nestStrength != nil }
    public func resource(_ r: Resource) -> Int { r == .nectar ? nectar : pollen }
}

/// Counts kept for awards and stats.
public struct PlayerStats: Codable, Hashable, Sendable {
    public var rerolls = 0
    public var follows = 0
    public var grows = 0
    public var turns = 0
    public init() {}
}

/// Where a bee is.
public enum Spot: Codable, Hashable, Sendable {
    case home
    /// Landed on a meadow's flower.
    case flower(Int)
    /// On a meadow's claim track, `step` spaces up (0 = just joined).
    case track(Int, step: Int)

    public var meadow: Int? {
        switch self {
        case .home: nil
        case .flower(let m), .track(let m, _): m
        }
    }

    /// On meadow `m`'s claim track, at any step.
    public func isOnTrack(of m: Int) -> Bool {
        if case .track(m, _) = self { true } else { false }
    }
}

/// Where a flying bee can go.
public enum Destination: Codable, Hashable, Sendable {
    case home
    case flower(Int)
    case track(Int)

}

public enum Face: String, Codable, Hashable, Sendable, CaseIterable {
    case fly, nectar, pollen, dance, buzz, garden
}

public struct Die: Codable, Hashable, Sendable {
    public var face: Face
    public var used: Bool
    /// Used up without doing its action: put in the Honey Press or set aside (Mustard Field).
    /// Such a die can't be used again with Linden Lane.
    public var spent: Bool = false

    public init(face: Face, used: Bool = false, spent: Bool = false) {
        self.face = face
        self.used = used
        self.spent = spent
    }
}

public struct GameResult: Codable, Hashable, Sendable {
    /// Final score by seat, mission bonus included.
    public var scores: [Int]
    /// Whether each seat's kept mission was met.
    public var missionsMet: [Bool]
    /// Mission points each seat got (the tie bonus when tied with 3 or more players).
    public var missionPoints: [Int]
    public var winners: [Int]
    /// The top score was shared and the tiebreaker decided it.
    public var wonOnTiebreak: Bool
    /// How a solo game ended; nil in a game between hives.
    public var solo: SoloEnd? = nil

    /// Solo: the Paper Nest won.
    public var nestWon: Bool { solo != nil && winners.count == 1 && winners != [0] }
}

/// How a solo game against the Paper Nest ended.
public enum SoloEnd: String, Codable, Hashable, Sendable {
    /// The nest climbed past its top level: the wasps win.
    case nestTopped
    /// The nest reached the target score: the wasps win.
    case nestReachedTarget
    /// You reached the target score: you win.
    case youReachedTarget
    /// The meadows ran out: the higher score wins.
    case outOfMeadows
}

/// The solo game's extra state.
public struct Solo: Codable, Hashable, Sendable {
    /// Your seat (0) and the nest's (1).
    public var player: Int
    public var nest: Int
    /// What the nest has done this turn (or on its last turn), oldest first.
    public var log: [NestEvent]
}

/// One thing the wasps did, for the app to show and animate.
public enum NestEvent: Codable, Hashable, Sendable {
    /// A wasp die rolled this face.
    case rolled(die: Int, Face)
    /// You paid to roll it again.
    case rerolled(die: Int, Face)
    /// The die would do nothing, so it's put aside (and can't be followed).
    case discarded(die: Int)
    /// The die acts.
    case acted(die: Int, Face)
    /// A wasp flew from the nest onto a meadow's claim track.
    case flew(wasp: Int, meadow: Int)
    /// A wasp climbed to this step (0 = bottom).
    case climbed(wasp: Int, meadow: Int, step: Int)
    /// The nest claimed a meadow.
    case claimed(meadow: Int)
    /// The nest gained Nectar or Pollen.
    case gained(Resource, Int)
    /// You lost Nectar or Pollen (to the wasps if `stolen`).
    case youLost(Resource, Int, stolen: Bool)
    /// One of your bees slipped down its track.
    case pushed(bee: Int, meadow: Int, toStep: Int)
    /// The nest's Nectar was full: it grew a level.
    case grew(level: Int)
    /// The nest's Pollen was full: the swarm acts out these faces.
    case swarm([Face])
    /// A swarm face that would do nothing.
    case swarmFizzled(Face)
    /// A swarm face acts.
    case swarmActed(Face)
    /// One of your watches went off on the last wasp die, for `cost` Pollen.
    case watched(Watch, cost: Int)
}

