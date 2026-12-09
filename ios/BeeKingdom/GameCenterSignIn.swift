import GameKit
import UIKit

/// Game Center, for achievements and leaderboards only (online games go through the TarGames
/// server, see Online/). Signs in when the app opens; then the awards are reported and Sudoku and
/// Trail get a leaderboard name if they haven't one yet.
@MainActor
enum GameCenterSignIn {
    private static var started = false

    static func start() {
        guard !started else { return }
        started = true
        GKLocalPlayer.local.authenticateHandler = { vc, error in
            MainActor.assumeIsolated {
                if let vc {
                    // Game Center's own sign-in sheet, over whatever is on screen.
                    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
                    var top = scene?.keyWindow?.rootViewController
                    while let next = top?.presentedViewController { top = next }
                    top?.present(vc, animated: true)
                    return
                }
                if let error { print("Game Center sign-in: \(error.localizedDescription)") }
                guard GKLocalPlayer.local.isAuthenticated else { return }
                TGPlayer.fromGameCenter()
                Task { await RecordStore.shared.reportToGameCenter() }
                Task { await AppDelegate.hub?.signUpForInvites() }
            }
        }
    }
}
