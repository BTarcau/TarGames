#if DEBUG && targetEnvironment(simulator)
import Foundation
import UIKit

/// Debug builds in the simulator only: online play between simulators on one Mac, through a
/// folder they all can reach, acting like Game Center's turn-based matches (one phone holds the
/// turn, turns time out to the next seat, games are joined with a code). For testing the online
/// screens end to end without Game Center accounts. Start the app with `-localOnline [Name]`.
@MainActor
final class LocalTransport: MatchTransport {
    let name = "Simulator test link"
    let canInvite = false
    let isSignedIn = true
    let playerName: String
    let events: AsyncStream<MatchEvent>
    private let continuation: AsyncStream<MatchEvent>.Continuation
    private let me: String
    private let folder: URL
    private var seen: [String: Date] = [:]
    private var poller: Task<Void, Never>?

    /// What's kept in the shared folder for each match.
    private struct Stored: Codable {
        var id: String
        var data: Data
        var players: [Slot]
        var current: Int?
        var over: Bool
        var code: Int?
        /// When the current turn runs out and passes to the next seat.
        var turnEnds: Date?
        var reminders: [String: Date] = [:]
        /// Players who took the finished game off their list, as with Game Center's remove.
        var removedBy: [String]? = nil
        /// Side moves waiting for the phone holding the game, as Game Center's exchanges.
        var side: [Side]? = nil

        func isListed(for player: String) -> Bool {
            players.contains { $0.playerID == player } && !(removedBy ?? []).contains(player)
        }
    }

    private struct Side: Codable {
        var id: String
        var seat: Int
        var data: Data
    }

    private struct Slot: Codable {
        var playerID: String?
        var name: String?
        var status: MatchParticipant.Status
        var lastTurn: Date?
    }

    init(playerName: String) {
        self.playerName = playerName
        let env = ProcessInfo.processInfo.environment
        me = env["SIMULATOR_UDID"] ?? UIDevice.current.identifierForVendor?.uuidString ?? "me"
        let home = env["SIMULATOR_HOST_HOME"] ?? NSTemporaryDirectory()
        folder = URL(fileURLWithPath: home).appendingPathComponent("Library/Caches/BeeKingdomLocalMatches")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var c: AsyncStream<MatchEvent>.Continuation!
        events = AsyncStream { c = $0 }
        continuation = c
        poller = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.poll()
            }
        }
    }

    func signIn() async {}

    func loadMatches() async throws -> [MatchRecord] {
        allStored().filter { $0.isListed(for: me) }.map(record)
    }

    func reload(_ id: String) async throws -> MatchRecord {
        guard let s = load(id) else { throw MatchTransportError.noMatchFound }
        return record(s)
    }

    func findMatch(players: Int, code: Int?) async throws -> MatchRecord {
        if let code {
            // Already in a game with this code: open it.
            if let mine = allStored().first(where: { $0.code == code && !$0.over && $0.players.contains { $0.playerID == me } }) {
                return record(mine)
            }
            // A game with this code and a free seat: take the first free seat.
            if var open = allStored().first(where: { $0.code == code && !$0.over && $0.players.contains { $0.playerID == nil } }) {
                let seat = open.players.firstIndex { $0.playerID == nil }!
                open.players[seat] = Slot(playerID: me, name: playerName, status: .joined)
                store(open)
                return record(open)
            }
        }
        var slots = [Slot(playerID: me, name: playerName, status: .joined)]
        slots += Array(repeating: Slot(playerID: nil, name: nil, status: .waiting), count: players - 1)
        let s = Stored(id: UUID().uuidString, data: Data(), players: slots, current: 0, over: false, code: code)
        store(s)
        return record(s)
    }

    func save(_ data: Data, in id: String) async throws {
        guard var s = load(id), s.current == seat(in: s) else { throw MatchTransportError.notYourTurn }
        s.data = data
        store(s)
    }

    func pass(_ data: Data, in id: String, to seat: Int, timeout: TimeInterval, message: String) async throws {
        guard var s = load(id), let mine = self.seat(in: s), s.current == mine else { throw MatchTransportError.notYourTurn }
        s.data = data
        s.players[mine].lastTurn = .now
        s.current = seat
        s.turnEnds = Date.now.addingTimeInterval(timeout)
        store(s)
    }

    func end(_ data: Data, in id: String, winners: [Int]) async throws {
        guard var s = load(id) else { throw MatchTransportError.noMatchFound }
        s.data = data
        s.over = true
        s.current = nil
        for i in s.players.indices where s.players[i].status == .joined { s.players[i].status = .done }
        store(s)
    }

    func sendSideMove(_ data: Data, in id: String) async throws {
        guard var s = load(id), let mine = seat(in: s), s.current != mine else { throw MatchTransportError.failed("Not for the phone holding the game.") }
        s.side = (s.side ?? []) + [Side(id: UUID().uuidString, seat: mine, data: data)]
        store(s)
    }

    func resolveSideMoves(_ ids: [String], data: Data, in id: String) async throws -> Set<String> {
        guard var s = load(id), s.current == seat(in: s) else { throw MatchTransportError.notYourTurn }
        s.data = data
        s.side = (s.side ?? []).filter { !ids.contains($0.id) }
        store(s)
        return Set(ids)
    }

    func remind(seat: Int, in id: String) async throws {
        guard var s = load(id), s.players.indices.contains(seat), let who = s.players[seat].playerID else { return }
        s.reminders[who] = .now
        store(s)
    }

    func quit(_ id: String, data: Data?, nextSeat: Int?) async throws {
        guard var s = load(id), let mine = seat(in: s) else { return }
        s.players[mine].status = .left
        if s.current == mine {
            if let data { s.data = data }
            s.current = nextSeat
        }
        store(s)
    }

    func remove(_ id: String) async throws {
        guard var s = load(id) else { return }
        s.removedBy = (s.removedBy ?? []) + [me]
        // The file goes once every player has removed it, so the others still hear it ended.
        if s.players.allSatisfy({ $0.playerID.map { s.removedBy!.contains($0) } ?? true }) {
            try? FileManager.default.removeItem(at: url(id))
        } else {
            store(s)
        }
    }

    // MARK: - Polling the folder

    private func poll() {
        for var s in allStored() where s.isListed(for: me) {
            // A turn that ran out passes to the next seat still in the game, as Game Center does.
            if let ends = s.turnEnds, Date.now >= ends, let current = s.current, !s.over {
                let n = s.players.count
                if let next = (1..<n).map({ (current + $0) % n }).first(where: { s.players[$0].status != .left }) {
                    s.current = next
                    s.turnEnds = nil
                    store(s)
                    // Tell this phone too: it may be the one the turn just passed to.
                    continuation.yield(.updated(record(s), becameActive: false))
                    continue
                }
            }
            let modified = (try? url(s.id).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if let last = seen[s.id], last >= modified { continue }
            let first = seen[s.id] == nil
            seen[s.id] = modified
            if first { continue }
            if s.reminders[me].map({ Date.now.timeIntervalSince($0) < 3 }) == true {
                print("Reminder received for \(s.id)")
            }
            continuation.yield(s.over ? .ended(record(s)) : .updated(record(s), becameActive: false))
        }
    }

    private func seat(in s: Stored) -> Int? { s.players.firstIndex { $0.playerID == me } }

    private func record(_ s: Stored) -> MatchRecord {
        var r = MatchRecord(id: s.id, data: s.data,
                            participants: s.players.map {
                                MatchParticipant(playerID: $0.playerID, name: $0.name, status: $0.status,
                                                 isLocal: $0.playerID == me, lastTurn: $0.lastTurn)
                            },
                            currentSeat: s.current, isOver: s.over, code: s.code)
        if s.current != nil, s.current == seat(in: s) {
            r.sideMoves = (s.side ?? []).map { SideMove(id: $0.id, seat: $0.seat, data: $0.data) }
        }
        return r
    }

    private func url(_ id: String) -> URL { folder.appendingPathComponent("\(id).json") }

    private func load(_ id: String) -> Stored? {
        (try? Data(contentsOf: url(id))).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
    }

    private func store(_ s: Stored) {
        try? JSONEncoder().encode(s).write(to: url(s.id), options: .atomic)
        seen[s.id] = (try? url(s.id).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    private func allStored() -> [Stored] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { (try? Data(contentsOf: $0)).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) } }
    }
}
#endif
