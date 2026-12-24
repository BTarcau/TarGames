import SwiftUI
import GameKit

/// One level's Game Center leaderboard: everyone's total points on that level's webs.
struct WebsLeaders: View {
    let level: WebsLevel
    /// This player's total, so the list is read again when it changes.
    let points: Int
    /// How many of the level's webs this player has solved, for their own row when Game Center has no count.
    let solved: Int
    /// The most room the rows may take; past it they scroll by themselves. Nil shows them all.
    var tallest: CGFloat?

    struct Row: Identifiable, Sendable {
        var id: Int { rank }
        var rank: Int
        var name: String
        var points: Int
        /// How many webs the points come from; 0 when the score was sent before the app kept count.
        var webs: Int
        var me: Bool
    }

    @State private var rows: [Row] = []
    @State private var note = "Loading…"
    @State private var rowsHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "\(level.name) leaderboard", note: "webs solved · total points")
            if rows.isEmpty {
                Text(note).font(.fellItalic(17)).foregroundStyle(Theme.muted)
            }
            if let tallest {
                ScrollView {
                    list.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowsHeight = $0 }
                }
                .frame(height: min(rowsHeight, tallest))
                .scrollBounceBehavior(.basedOnSize)
            } else {
                list
            }
        }
        .task(id: points) { await load() }
    }

    private var list: some View {
        VStack(spacing: 8) {
            ForEach(rows) { r in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(r.rank)").font(.fellItalic(17)).foregroundStyle(Theme.muted).frame(minWidth: 26, alignment: .leading)
                    Text(r.name).font(.fell(19)).foregroundStyle(r.me ? Theme.accent : Theme.ink).lineLimit(1)
                    Spacer(minLength: 8)
                    // after a level is started over, the total on the board still comes from the old count
                    let webs = r.webs > 0 ? r.webs : r.me ? solved : 0
                    if webs > 0 {
                        Text(webs == 1 ? "1 web" : "\(webs) webs").font(.fellItalic(17)).foregroundStyle(Theme.muted)
                            .accessibilityLabel(webs == 1 ? "1 web solved," : "\(webs) webs solved,")
                    }
                    Text("\(r.points)").font(.fell(19)).monospacedDigit().foregroundStyle(Theme.ink).frame(minWidth: 52, alignment: .trailing)
                        .accessibilityLabel("\(r.points) points")
                }
                .padding(.vertical, 5)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func load() async {
        if let count = WebsModel.argument("-webs-leaders").flatMap(Int.init), count > 0 {
            rows = (1...count).map { Row(rank: $0, name: "Player \($0)", points: 9000 / $0, webs: 80 / $0, me: $0 == 2) }
            return
        }
        guard GKLocalPlayer.local.isAuthenticated else {
            note = "Sign in to Game Center in Settings to join the leaderboard."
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
            Row(rank: e.rank, name: e.player.displayName, points: e.score, webs: e.context, me: e.player.gamePlayerID == me)
        }
        var out = top.map(row)
        if let mine, !out.contains(where: \.me) { out.append(row(mine)) }
        // ties share a rank, and rows need their own
        for i in out.indices.dropFirst() where out[i].rank <= out[i - 1].rank { out[i].rank = out[i - 1].rank + 1 }
        return out
    }
}
