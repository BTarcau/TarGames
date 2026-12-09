import Foundation
import BeeKingdomCore

/// Dice that can't do anything right now, and why, in a few words for the tray.
extension GameSession {
    /// The faces of `seat`'s unused dice that have at least one move in `legal` (dice showing the
    /// same face can do the same things).
    func usableFaces(in legal: [Action]) -> Set<Face> {
        let dice = state.dice
        return Set(legal.compactMap { a -> Face? in
            if case .useDie(let j, _) = a, dice.indices.contains(j) { return dice[j].face }
            return nil
        })
    }

    /// Why a die with this face has no move for `seat` now, as one short sentence worked out from
    /// the hive: no bee where it would gather, a full store, nothing to climb, or no way to grow.
    func idleReason(_ face: Face, seat: Int) -> String {
        let p = state.players[seat]
        let cap = engine.maxResource(of: p)
        // A bee gathers at its meadow: on the flower or on the claim track.
        func atMeadow(_ r: Resource) -> Bool {
            p.bees.contains { spot in spot.meadow.map { engine.meadow($0).res == r } ?? false }
        }
        switch face {
        case .nectar:
            if p.nectar >= cap { return "Your Nectar store is full (\(cap) of \(cap))." }
            if !p.bees.contains(.home) && !atMeadow(.nectar) { return "No bee at home or at a Nectar meadow." }
        case .pollen:
            if p.pollen >= cap { return "Your Pollen store is full (\(cap) of \(cap))." }
            if !atMeadow(.pollen) { return "No bee at a Pollen meadow." }
        case .dance, .buzz:
            let track: ClaimTrack = face == .dance ? .waggleDance : .buzz
            return "No bee on a \(track.name) track."
        case .fly:
            return "No bee can move."
        case .garden:
            let grow: String
            if let cost = engine.growCost(seat, state) {
                grow = "Growing costs \(cost) Nectar or Pollen (you have \(p.nectar) and \(p.pollen))"
            } else {
                grow = "Your hive can't grow any bigger"
            }
            let powers = p.claimed.contains { engine.meadow($0).power != nil }
            return grow + (powers ? ", and none of your meadows' powers would do anything now."
                                  : ", and you've claimed no meadow with a power to use.")
        }
        return "It can't do anything right now."
    }
}
