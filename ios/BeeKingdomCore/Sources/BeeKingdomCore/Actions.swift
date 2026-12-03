import Foundation

/// One choice a player makes. The engine lists the legal ones with `legalActions(in:for:)`.
public enum Action: Codable, Hashable, Sendable {
    /// Keep one of the dealt missions (0 or 1).
    case keepMission(Int)
    /// Use one of your dice.
    case useDie(Int, Effect)
    /// Pay Nectar to roll these unused dice again.
    case reroll([Int])
    /// Honey Press: put two unused dice in to set a third to any face. Once a turn.
    case press(spend: [Int], die: Int, face: Face)
    /// Grow the hive one level, paying the whole cost in one resource.
    case grow(pay: Resource)
    case endTurn
    /// Pay Pollen to copy the die just used.
    case follow(Effect)
    /// Don't follow.
    case pass
}

/// What a die (or a followed die) does.
public enum Effect: Codable, Hashable, Sendable {
    /// Fly a bee. Landing on a flower may use that meadow's power right away (`power` nil = don't).
    case fly(bee: Int, to: Destination, power: PowerTarget?)
    /// Sip Nectar or Dust Pollen.
    case gather
    /// Move a bee one step up its claim track (Waggle Dance or Buzz).
    case advance(bee: Int)
    /// Tend the Garden: use the power of a meadow you've claimed.
    case usePower(meadow: Int, PowerTarget)
}

/// The choice inside a power, when it needs one.
public enum PowerTarget: Codable, Hashable, Sendable {
    case nothing
    case bee(Int)
    case fly(bee: Int, to: Destination)
}

/// Numbers the rulebook sets that aren't printed on cards. Change them here.
public struct Rules: Codable, Hashable, Sendable {
    /// Nectar for one reroll of any number of unused dice.
    public var rerollCost = 1
    /// Pollen to follow another player's die.
    public var followCost = 1
    /// Meadows face up on the table: number of players plus this.
    public var extraMeadows = 2
    public var missionsDealt = 2
    /// Used while a mission's bonus is still blank in cards.json.
    public var placeholderMissionBonus = 3

    public init() {}
}

public enum EngineError: Error, Equatable, Sendable {
    case notYourTurn
    case illegal(Action)
    case gameOver
}

/// A meadow power: what Tend the Garden (or landing on the flower) does. Written in cards.json's
/// `power` field as a short code. Codes this engine doesn't know yet do nothing and aren't offered.
public enum Power: Hashable, Sendable {
    /// "nectar+2", "pollen+1"
    case gain(Resource, Int)
    /// "dance", "buzz" (one bee up a track of that kind) or "advance" (any track)
    case advance(ClaimTrack?)
    /// "fly": fly a bee, without that landing using a power.
    case fly

    public init?(code: String?) {
        guard let code = code?.trimmingCharacters(in: .whitespaces).lowercased(), !code.isEmpty else { return nil }
        switch code {
        case "dance": self = .advance(.waggleDance)
        case "buzz": self = .advance(.buzz)
        case "advance": self = .advance(nil)
        case "fly": self = .fly
        default:
            let parts = code.split(separator: "+")
            guard parts.count == 2, let n = Int(parts[1]), n > 0 else { return nil }
            switch parts[0] {
            case "nectar": self = .gain(.nectar, n)
            case "pollen": self = .gain(.pollen, n)
            default: return nil
            }
        }
    }
}

extension Meadow {
    /// Points, with a stand-in until the real number comes from the card photos.
    public var value: Int { points ?? 2 + num % 3 }
    /// Steps on the claim track, with a stand-in until the real number comes from the photos.
    public var length: Int { trackLen ?? 2 + (num / 3) % 3 }
    public var parsedPower: Power? { Power(code: power) }
}
