import Foundation
import GameKit
import BeeKingdomCore

/// The phone owner's Bee Kingdom record (stats and awards), saved on the phone and reported
/// to Game Center as achievements and leaderboard scores when the player is signed in.
@MainActor @Observable
final class RecordStore {
    static let shared = RecordStore()

    private(set) var record: PlayerRecord

    private init() {
        if let data = try? Data(contentsOf: Self.url),
           let saved = try? JSONDecoder().decode(PlayerRecord.self, from: data) {
            record = saved
        } else {
            record = PlayerRecord()
        }
    }

    static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("bee-kingdom-record.json")
    }

    func isEarned(_ award: String) -> Bool { record.earned[award] != nil }

    /// Counts a finished game for the owner's seat. Returns the awards earned for the first time
    /// (empty if none, or if this game was already counted).
    func finished(_ state: GameState, seat: Int, gameID: String, engine: Engine) -> [String] {
        guard let new = record.record(state, seat: seat, gameID: gameID, engine: engine) else { return [] }
        save()
        Task { await reportToGameCenter() }
        return new
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(record).write(to: Self.url, options: .atomic)
        } catch {
            print("Couldn't save the Bee Kingdom record: \(error)")
        }
    }

    // MARK: - Game Center

    /// Game Center ids. These must match the achievements and leaderboards set up for the app in
    /// App Store Connect (Features → Game Center).
    enum GameCenterID {
        static func achievement(_ award: String) -> String { "bk." + award.replacingOccurrences(of: "-", with: "_") }
        static let wins = "bk.wins"
        static let bestScore = "bk.best_score"
        static let soloBest = "bk.solo_best"
    }

    /// Sends every earned award and the current scores. Game Center keeps the best of each,
    /// so sending them again is harmless; it also catches up on games played while signed out.
    func reportToGameCenter() async {
        guard GKLocalPlayer.local.isAuthenticated else { return }
        let r = record
        let achievements = r.earned.keys.map { id in
            let a = GKAchievement(identifier: GameCenterID.achievement(id))
            a.percentComplete = 100
            a.showsCompletionBanner = true
            return a
        }
        do {
            if !achievements.isEmpty { try await GKAchievement.report(achievements) }
            if r.wins > 0 {
                try await GKLeaderboard.submitScore(r.wins, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [GameCenterID.wins])
            }
            if r.bestScore > 0 {
                try await GKLeaderboard.submitScore(r.bestScore, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [GameCenterID.bestScore])
            }
            if r.soloBest > 0 {
                try await GKLeaderboard.submitScore(r.soloBest, context: 0, player: GKLocalPlayer.local, leaderboardIDs: [GameCenterID.soloBest])
            }
        } catch {
            print("Game Center report: \(error.localizedDescription)")
        }
    }
}
