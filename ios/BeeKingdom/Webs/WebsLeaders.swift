import SwiftUI
import GameKit

/// One level's Game Center leaderboard: everyone's total points on that level's webs.
struct WebsLeaders: View {
    let level: WebsLevel
    /// This player's total, so the list is read again when it changes.
    let points: Int

    struct Row: Identifiable, Sendable {
        var id: Int { rank }
        var rank: Int
        var name: String
        var points: Int
        var me: Bool
    }

    @State private var rows: [Row] = []
    @State private var note = "Loading…"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "\(level.name) leaderboard", note: "total points")
            if rows.isEmpty {
                Text(note).font(.fellItalic(17)).foregroundStyle(Theme.muted)
            }
            ForEach(rows) { r in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(r.rank)").font(.fellItalic(17)).foregroundStyle(Theme.muted).frame(minWidth: 26, alignment: .leading)
                    Text(r.name).font(.fell(19)).foregroundStyle(r.me ? Theme.accent : Theme.ink).lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(r.points)").font(.fell(19)).monospacedDigit().foregroundStyle(Theme.ink)
                }
                .padding(.vertical, 5)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
                .accessibilityElement(children: .combine)
            }
        }
        .task(id: points) { await load() }
    }

    private func load() async {
        guard GKLocalPlayer.local.isAuthenticated else {
            note = "Sign in to Game Center in the Settings app to join the leaderboard."
            return
        }
        do {
            rows = try await Self.read(level.leaderboardID)
            note = "Nobody is on it yet. Solve a web to be first."
        } catch {
            if !Task.isCancelled { note = "Couldn't reach the leaderboard." }
        }
    }

    /// The top 25, and this player below them if they're further down.
    private static func read(_ id: String) async throws -> [Row] {
        guard let board = try await GKLeaderboard.loadLeaderboards(IDs: [id]).first else { throw CocoaError(.fileNoSuchFile) }
        let (mine, top, _) = try await board.loadEntries(for: .global, timeScope: .allTime, range: NSRange(location: 1, length: 25))
        let me = GKLocalPlayer.local.gamePlayerID
        func row(_ e: GKLeaderboard.Entry) -> Row {
            Row(rank: e.rank, name: e.player.displayName, points: e.score, me: e.player.gamePlayerID == me)
        }
        var out = top.map(row)
        if let mine, !out.contains(where: \.me) { out.append(row(mine)) }
        // ties share a rank, and rows need their own
        for i in out.indices.dropFirst() where out[i].rank <= out[i - 1].rank { out[i].rank = out[i - 1].rank + 1 }
        return out
    }
}
