import Foundation

/// Bee Kingdom's card data, decoded from `bees/cards.json` (the one source shared with the web pages).
/// Numbers that come from the original cards (a meadow's points, track length and power, a mission's
/// bonus) decode as optional so a half-filled file still loads; `Engine` refuses a card set with blanks.
public struct CardSet: Decodable, Sendable {
    public let target: Int
    public let maxResource: Int
    public let diceTotal: Int
    public let start: Start
    public let levels: [Level]
    public let dice: [DieFace]
    public let hives: [Hive]
    public let paperNest: PaperNest
    public let meadows: [Meadow]
    public let missions: [Mission]
    public let awards: [Award]

    public static func load(from url: URL) throws -> CardSet {
        try JSONDecoder().decode(CardSet.self, from: Data(contentsOf: url))
    }
}

public enum Resource: String, Codable, Hashable, Sendable, CaseIterable {
    case nectar = "N", pollen = "P"
}

public enum ClaimTrack: String, Codable, Hashable, Sendable {
    case waggleDance = "dance", buzz = "buzz"
    public var name: String { self == .waggleDance ? "Waggle Dance" : "Buzz" }
}

public struct Meadow: Decodable, Identifiable, Hashable, Sendable {
    public let num: Int
    public let name: String
    public let latin: String
    /// Path of the painting relative to bees/, e.g. "art/meadows/02-lavender-rows.jpg".
    public let painting: String
    public let res: Resource
    public let track: ClaimTrack
    public let points: Int?
    public let trackLen: Int?
    /// The power as display text. What it does is in `MeadowPowers`, keyed by `num`.
    public let power: String?
    public let flavor: String
    /// The card's place in the original print-and-play sheets, for checking against them.
    public let originalCard: Int?
    public var id: Int { num }
}

public struct Mission: Decodable, Hashable, Sendable {
    public let name: String
    public let goal: String
    public let bonus: Int?
    /// What a tied winner gets with 3 or more players; nil = the card has no tie rule.
    public let tieBonus: Int?
    public let flavor: String
}

public struct DieFace: Decodable, Hashable, Sendable {
    public let id: String
    public let icon: String
    public let name: String
    public let text: String
}

public struct Hive: Decodable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let color: String
    public let text: String
}

public struct PaperNest: Decodable, Hashable, Sendable {
    public let name: String
    public let color: String
    public let text: String
}

public struct Start: Decodable, Hashable, Sendable {
    public let bees: Int
    public let nectar: Int
    public let pollen: Int
}

public struct Level: Decodable, Hashable, Sendable {
    public let name: String
    public let cost: Int?
    public let dice: Int
    public let bees: Int
    public let points: Int
}

public struct Award: Decodable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let desc: String
    public let isNew: Bool?
}
