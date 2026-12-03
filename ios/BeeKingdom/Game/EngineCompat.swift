import BeeKingdomCore

// The few engine calls whose shape is changing while the card powers are being written
// (another branch). Everything version-specific the screens need is here, so catching up with
// the engine is a change to this one file.

extension Engine {
    /// Steps on a meadow's claim track.
    func trackLength(_ meadow: Int) -> Int { self.meadow(meadow).length }

    /// Points a mission card is worth when met.
    func missionWorth(_ mission: Int) -> Int { missionBonus(mission) }

    /// Mission points a seat got at the end of the game.
    func missionPointsWon(seat: Int, result: GameResult, state: GameState) -> Int {
        guard result.missionsMet[seat], let m = state.players[seat].mission else { return 0 }
        return missionWorth(m)
    }
}

extension GameState {
    /// Followers are deciding whether to copy a die with this face.
    var followingFace: Face? { payload(of: phase, "face") as? Face }

    /// Pollen a follow costs now (the engine may set it per die).
    func followCost(_ rules: Rules) -> Int { payload(of: phase, "cost") as? Int ?? rules.followCost }

    var isFollowing: Bool { if case .following = phase { true } else { false } }
    var isChoosingMission: Bool { if case .choosingMission = phase { true } else { false } }
}

/// Reads a labelled value out of an enum case's payload, whatever else the case carries.
private func payload(of value: Any, _ label: String) -> Any? {
    guard let caseChild = Mirror(reflecting: value).children.first else { return nil }
    return Mirror(reflecting: caseChild.value).children.first { $0.label == label }?.value
}

extension Die {
    /// Used up without doing its action (put in the Honey Press), when the engine tracks that.
    var wasSpent: Bool { Mirror(reflecting: self).children.first { $0.label == "spent" }?.value as? Bool ?? false }
}
