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

    /// The seat that has to decide next, or nil when the game is over.
    public var decider: Int? {
        switch phase {
        case .choosingMission(let seat): seat
        case .playing: active
        case .following(_, let queue, _): queue.first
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
}
