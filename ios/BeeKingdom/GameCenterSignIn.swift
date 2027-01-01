import GameKit
import UIKit
import BeeKingdomCore

/// Game Center: signs in when the app opens; then the awards are reported, Sudoku and Trail get a
/// leaderboard name if they haven't one yet, and online games (turn-based matches, see Online/)
/// start listening for turns.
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
                Task { await endOldMatches() }
            }
        }
    }

    /// Online games from before watches moved to the watch server (saved with an older version
    /// of the match data) can't carry on: this player leaves each one and takes it off their list.
    /// Runs on every sign-in; once they're gone there's nothing to do.
    private static func endOldMatches() async {
        guard let matches = try? await GKTurnBasedMatch.loadMatches(), !matches.isEmpty else { return }
        let me = GKLocalPlayer.local.gamePlayerID
        for match in matches {
            guard let data = match.matchData, !data.isEmpty, GlassOnlineMatch.isBeeKingdom(data),
                  OnlineMatch.isOlderThanWatchServer(data) else { continue }
            do {
                if match.status != .ended,
                   let mine = match.participants.first(where: { $0.player?.gamePlayerID == me }),
                   mine.matchOutcome == .none {
                    if match.currentParticipant?.player?.gamePlayerID == me {
                        let others = match.participants.filter {
                            $0.player?.gamePlayerID != me && $0.matchOutcome == .none
                        }
                        if others.isEmpty {
                            for p in match.participants where p.matchOutcome == .none { p.matchOutcome = .quit }
                            try await match.endMatchInTurn(withMatch: match.matchData ?? Data())
                        } else {
                            try await match.participantQuitInTurn(with: .quit, nextParticipants: others,
                                                                  turnTimeout: 7 * 24 * 3600, match: match.matchData ?? Data())
                        }
                    } else {
                        try await match.participantQuitOutOfTurn(with: .quit)
                    }
                }
                try await match.remove()
            } catch {
                print("Couldn't end an old Game Center match: \(error.localizedDescription)")
            }
        }
    }
}
