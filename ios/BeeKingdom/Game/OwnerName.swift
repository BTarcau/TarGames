import GameKit

/// The name of whoever owns this phone, to fill in the first player's name on a new game.
/// iOS doesn't give apps the owner's name (the device name reads just "iPhone"), so this is the
/// name they last typed, or else their Game Center name when they're signed in.
@MainActor
enum OwnerName {
    private static let key = "ownerName"

    static var suggestion: String {
        let saved = UserDefaults.standard.string(forKey: key) ?? ""
        if !saved.isEmpty { return saved }
        let player = GKLocalPlayer.local
        return player.isAuthenticated ? String(player.displayName.prefix(16)) : ""
    }

    /// Keeps the name the owner typed for themselves, for next time.
    static func remember(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty { UserDefaults.standard.set(String(n.prefix(16)), forKey: key) }
    }
}
