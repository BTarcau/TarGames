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
    /// The power again in everyday words, for players learning the game.
    public let plain: String?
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

/// The solo rival. Its numbers come from the original game's solo mats; see bees/PLAN.md Phase 3.
public struct PaperNest: Decodable, Hashable, Sendable {
    public let name: String
    public let color: String
    public let text: String
    /// Wasps in the nest, all there at the start.
    public let wasps: Int
    /// What you pay to make a wasp die roll again before it acts.
    public let rerollCost: [Resource: Int]
    /// Pollen to follow a wasp die.
    public let followCost: Int
    /// Only one of the first this-many wasp dice to act each turn can be followed.
    public let followFirst: Int
    /// A name for each level of the nest, and for the top it climbs to (a win).
    public let levelNames: [String]
    public let topName: String
    /// How hard the nest plays, easiest first.
    public let strengths: [NestStrength]

    enum CodingKeys: String, CodingKey {
        case name, color, text, wasps, rerollCost, followCost, followFirst, levelNames, topName, strengths
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        color = try c.decode(String.self, forKey: .color)
        text = try c.decode(String.self, forKey: .text)
        wasps = try c.decode(Int.self, forKey: .wasps)
        let cost = try c.decode([String: Int].self, forKey: .rerollCost)
        rerollCost = Dictionary(uniqueKeysWithValues: cost.compactMap { k, v in Resource(rawValue: k).map { ($0, v) } })
        followCost = try c.decode(Int.self, forKey: .followCost)
        followFirst = try c.decode(Int.self, forKey: .followFirst)
        levelNames = try c.decode([String].self, forKey: .levelNames)
        topName = try c.decode(String.self, forKey: .topName)
        strengths = try c.decode([NestStrength].self, forKey: .strengths)
    }
}

public struct NestStrength: Decodable, Hashable, Sendable {
    public let id: String
    public let name: String
    /// The most Nectar (and the most Pollen) the nest can hold. Full Nectar at the end of its
    /// turn grows the nest a level; full Pollen sends out the swarm.
    public let store: Int
    /// The faces the swarm acts out, in order, when the nest's Pollen is full.
    public let swarm: [Face]
    /// Bottom level first. Climbing past the last one is the top: the wasps win.
    public let levels: [NestLevel]
}

public struct NestLevel: Decodable, Hashable, Sendable {
    public let points: Int
    public let dice: Int
    /// What a Tend the Garden wasp die does at this level.
    public let raid: Raid
    public let text: String
}

/// A wasp raid (the nest's Tend the Garden).
public struct Raid: Decodable, Hashable, Sendable {
    public enum Kind: String, Decodable, Sendable {
        /// You lose the Nectar and Pollen listed.
        case lose
        /// The nest takes them from you.
        case steal
        /// The nest gains them.
        case gain
        /// One of your bees slips `steps` down its claim track.
        case push
        /// Every wasp on a `track` claim track climbs a step.
        case climb
        /// Every wasp at the nest flies out.
        case flyAll
    }
    public let kind: Kind
    public let nectar: Int
    public let pollen: Int
    public let steps: Int
    public let track: ClaimTrack?

    enum CodingKeys: String, CodingKey { case kind, N, P, steps, track }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(Kind.self, forKey: .kind)
        nectar = try c.decodeIfPresent(Int.self, forKey: .N) ?? 0
        pollen = try c.decodeIfPresent(Int.self, forKey: .P) ?? 0
        steps = try c.decodeIfPresent(Int.self, forKey: .steps) ?? 1
        track = try c.decodeIfPresent(ClaimTrack.self, forKey: .track)
    }

    public func amount(_ r: Resource) -> Int { r == .nectar ? nectar : pollen }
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
