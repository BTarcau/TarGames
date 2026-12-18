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
    /// No longer offered: growing is a Tend the Garden die's choice (`Effect.grow`). Kept so
    /// online games that recorded it still load.
    case grow(pay: Resource)
    case endTurn
    /// Pay Pollen to copy the die just used.
    case follow(Effect)
    /// Don't follow.
    case pass
    /// Solo: pay to roll the wasp die again before it acts.
    case rerollWasp
    /// Solo: let the wasp die act.
    case letWaspGo
    /// Watch games: set your watches, the whole list at once (empty: none). Free, and any hive may
    /// do it at any time, in the middle of someone else's turn too; it counts at once.
    case watches([Watch])

    public var isWatch: Bool { if case .watches = self { true } else { false } }
}

/// What a die (or a followed die) does.
public indirect enum Effect: Codable, Hashable, Sendable {
    /// Fly a bee. Landing on a flower may use that meadow's power right away (`power` nil = don't).
    case fly(bee: Int, to: Destination, power: PowerTarget?)
    /// Sip Nectar or Dust Pollen.
    case gather
    /// Move a bee one step up its claim track (Waggle Dance or Buzz).
    case advance(bee: Int)
    /// Tend the Garden: use the power of a meadow you've claimed.
    case usePower(meadow: Int, PowerTarget)
    /// Tend the Garden: grow the hive one level, paying the whole cost in one resource.
    case grow(pay: Resource)
}

/// The choices inside a meadow power. Which ones a power takes is in `Power`.
public indirect enum PowerTarget: Codable, Hashable, Sendable {
    /// The power needs no choice.
    case nothing
    /// One of your bees.
    case bee(Int)
    /// Lilac Bush: one of your bees goes down a step so another goes up one.
    case bees(down: Int, up: Int)
    /// Another hive's bee.
    case otherBee(seat: Int, bee: Int)
    /// Thistle Hill: bees of two different other hives.
    case otherBees(seat: Int, bee: Int, seat2: Int, bee2: Int)
    /// Sage Garden: fly two different bees of yours.
    case flyTwo(bee: Int, to: Destination, bee2: Int, to2: Destination)
    /// Foxglove Glen: a bee on a claim track moves to another meadow's track, keeping its steps.
    case move(bee: Int, to: Int)
    /// Yarrow Bank: a bee on a claim track comes home and you gain its steps in this resource.
    case callHome(bee: Int, gain: Resource)
    /// How much to convert (Rosemary Hedge, Aster Ridge).
    case amount(Int)
    /// Another hive (to take from).
    case hive(Int)
    /// Marigold Terrace: grow, paying this much Nectar and the rest in Pollen.
    case grow(nectar: Int)
    /// Unused dice (to reroll, or to set aside).
    case dice([Int])
    /// Goldenrod Ditch: turn an unused die to this face.
    case setDie(Int, Face)
    /// Linden Lane: use one of your used dice again.
    case reuse(die: Int, Effect)
    /// Orange Grove: take any action.
    case action(Face, Effect)
    /// Bee Balm Border, Pumpkin Patch: use another hive's claimed meadow's power.
    case borrow(seat: Int, meadow: Int, PowerTarget)
    /// Poppy Meadow: use the power of a meadow on the table.
    case table(meadow: Int, PowerTarget)
    /// Calendula Bed: swap this meadow (with no bees on it) for a new one from the deck.
    case swap(meadow: Int)
}

/// Numbers the rulebook sets that aren't printed on cards. Change them here.
public struct Rules: Codable, Hashable, Sendable {
    /// Nectar for each reroll after the turn's free one.
    public var rerollCost = 1
    /// Pollen to follow another player's die.
    public var followCost = 1
    /// Meadows face up on the table: number of players plus this.
    public var extraMeadows = 2
    public var missionsDealt = 2

    public init() {}
}

public enum EngineError: Error, Equatable, Sendable {
    case notYourTurn
    case illegal(Action)
    case gameOver
}
