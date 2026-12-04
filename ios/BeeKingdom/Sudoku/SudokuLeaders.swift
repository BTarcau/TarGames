import SwiftUI

/// The family leaderboard's state: today's Daily and the best times, the player's name, and the
/// admin mode behind the hidden gesture. Talks only to the TarGames leaderboard server.
@MainActor @Observable
final class SudokuLeaders {
    enum Board: Hashable { case daily, best }

    struct Row: Decodable, Sendable {
        var id: String
        var name: String
        var time: Int
        var mistakes: Int
        var hints: Int
        var level: String?

        private enum Keys: String, CodingKey { case id, name, time, mistakes, hints, level }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            id = (try? c.decode(String.self, forKey: .id)) ?? ""
            name = (try? c.decode(String.self, forKey: .name)) ?? ""
            time = Int(((try? c.decode(Double.self, forKey: .time)) ?? 0).rounded())
            mistakes = Int((try? c.decode(Double.self, forKey: .mistakes)) ?? 0)
            hints = Int((try? c.decode(Double.self, forKey: .hints)) ?? 0)
            level = try? c.decode(String.self, forKey: .level)
        }
    }
    private struct Rows: Decodable, Sendable { var rows: [Row]? }

    private(set) var tab = Board.daily
    private(set) var admin = false
    /// The day shown in admin mode (nil: today).
    private(set) var date: String?
    private(set) var rows: [Row] = []
    /// Which board and day the rows on screen belong to (nil until the first answer).
    private(set) var shown: (tab: Board, day: String)?
    private(set) var note = ""
    private(set) var players: [TGLeaderboard.Player]?
    private(set) var playersFailed = false
    private(set) var player = TGPlayer.current
    /// The name box is open (always, until there is a player).
    var naming = false
    var nameInput = ""
    private var ticket = 0

    var day: String { (admin ? date : nil) ?? TGDay.today() }

    func load() {
        ticket += 1
        let mine = ticket, tab = tab, day = day, admin = admin
        note = "Loading…"
        Task {
            do {
                let data = try await TGLeaderboard.get(Rows.self, game: "sudoku", path: tab == .daily ? "/daily" : "/best",
                                                       params: tab == .daily ? ["date": day] : admin ? ["all": "1"] : [:])
                guard mine == ticket else { return }
                rows = data.rows ?? []
                shown = (tab, day)
                note = admin
                    ? (tab == .daily ? "Removing a daily score takes it off that day only." : "Every player's best time on each level. Removing one doesn't touch the dailies.")
                    : (tab == .daily ? "Everyone gets the same puzzle today." : "Fastest solve on each level.")
            } catch {
                guard mine == ticket else { return }
                note = "Couldn't reach the leaderboard. Check your connection."
            }
        }
    }

    func show(_ board: Board) { tab = board; load() }

    // MARK: The player

    func join() {
        let name = String(nameInput.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20))
        guard !name.isEmpty else { return }
        player = TGPlayer.set(name: name)
        naming = false
        load()
    }

    func startRename() {
        nameInput = player?.name ?? ""
        naming = true
    }

    /// A rename done in admin mode reaches the renamed person's phone here.
    func syncPlayer() {
        guard player != nil else { return }
        Task {
            _ = try? await TGLeaderboard.players()
            player = TGPlayer.current
        }
    }

    // MARK: Admin

    func enterAdmin() { admin = true; date = TGDay.today(); tab = .daily }
    func exitAdmin() { admin = false; date = nil; load() }
    func earlier() { date = TGDay.before(day); load() }
    func later() { if day < TGDay.today() { date = TGDay.after(day); load() } }

    func loadPlayers() {
        Task {
            do {
                players = try await TGLeaderboard.players()
                playersFailed = false
                player = TGPlayer.current
            } catch {
                playersFailed = true
            }
        }
    }

    /// Runs an admin change, then reloads; a failure shows the server's words under the list.
    private func change(_ path: String, _ body: [String: any Sendable]) async -> Bool {
        do {
            try await TGLeaderboard.post(game: "sudoku", path: path, body: body)
            load()
            if admin { loadPlayers() }
            return true
        } catch {
            note = error.localizedDescription
            return false
        }
    }

    func remove(_ row: Row) async -> Bool {
        guard let shown else { return false }
        return shown.tab == .daily
            ? await change("/admin/delete-daily", ["date": shown.day, "id": row.id])
            : await change("/admin/delete-best", ["level": row.level ?? "", "id": row.id])
    }

    func removePlayer(_ id: String) async -> Bool { await change("/admin/remove-player", ["id": id]) }

    func rename(_ id: String, to name: String) async -> Bool { await change("/admin/rename", ["id": id, "name": name]) }
}
