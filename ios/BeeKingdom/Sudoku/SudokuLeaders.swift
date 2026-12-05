import SwiftUI

/// The family leaderboard's state: today's Daily and the best times, and the player's name (taken
/// from Game Center when there isn't one yet). Talks only to the TarGames leaderboard server.
@MainActor @Observable
final class SudokuLeaders {
    enum Board: Hashable { case daily, best }

    struct Row: Decodable, Sendable {
        var id: String
        var name: String
        var time: Int
        var mistakes: Int
        var hints: Int
        /// Seconds added for hints and mistakes past the first 3 (already inside `time`).
        var penalty: Int
        var level: String?

        private enum Keys: String, CodingKey { case id, name, time, mistakes, hints, penalty, level }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            id = (try? c.decode(String.self, forKey: .id)) ?? ""
            name = (try? c.decode(String.self, forKey: .name)) ?? ""
            time = Int(((try? c.decode(Double.self, forKey: .time)) ?? 0).rounded())
            mistakes = Int((try? c.decode(Double.self, forKey: .mistakes)) ?? 0)
            hints = Int((try? c.decode(Double.self, forKey: .hints)) ?? 0)
            penalty = Int((try? c.decode(Double.self, forKey: .penalty)) ?? 0)
            level = try? c.decode(String.self, forKey: .level)
        }
    }
    private struct Rows: Decodable, Sendable { var rows: [Row]? }

    private(set) var tab = Board.daily
    private(set) var rows: [Row] = []
    /// Which board and day the rows on screen belong to (nil until the first answer).
    private(set) var shown: (tab: Board, day: String)?
    private(set) var note = ""
    private(set) var player = TGPlayer.current
    /// The name box is open (always, until there is a player).
    var naming = false
    var nameInput = ""
    private var ticket = 0

    var day: String { TGDay.today() }

    func load() {
        ticket += 1
        let mine = ticket, tab = tab, day = day
        note = "Loading…"
        if player == nil { player = TGPlayer.fromGameCenter() }
        Task {
            do {
                let data = try await TGLeaderboard.get(Rows.self, game: "sudoku", path: tab == .daily ? "/daily" : "/best",
                                                       params: tab == .daily ? ["date": day] : [:])
                guard mine == ticket else { return }
                rows = data.rows ?? []
                shown = (tab, day)
                note = (tab == .daily ? "Everyone gets the same puzzle today." : "Fastest solve on each level.")
                    + " Each hint or mistake past 3 adds 30 seconds."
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

    /// Brings this phone's name and id in line with the leaderboard (the same name on another phone).
    func syncPlayer() {
        guard player != nil else { return }
        Task {
            _ = try? await TGLeaderboard.players()
            player = TGPlayer.current
        }
    }
}
