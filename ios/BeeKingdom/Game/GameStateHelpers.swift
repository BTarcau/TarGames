import BeeKingdomCore

// Small readers for the engine's phase, used by the screens.

extension GameState {
    /// Followers are deciding whether to copy a die with this face.
    var followingFace: Face? { if case .following(let face, _, _) = phase { face } else { nil } }

    /// Pollen a follow costs now (Orange Grove's follows are free).
    var followCost: Int? { if case .following(_, _, let cost) = phase { cost } else { nil } }

    var isFollowing: Bool { if case .following = phase { true } else { false } }
    var isChoosingMission: Bool { if case .choosingMission = phase { true } else { false } }

    /// Solo: the wasp die waiting for you to let it act or pay to reroll it.
    var waitingWaspDie: Int? { if case .waspDie(let die) = phase { die } else { nil } }
}

extension Mission {
    /// "+5", or "+5 · tied +2" when the card has a tie bonus (3 or more players).
    func bonusText(players: Int) -> String {
        let main = "+\(bonus ?? 0)"
        guard let tieBonus, players >= 3 else { return main }
        return "\(main) · tied +\(tieBonus)"
    }
}
