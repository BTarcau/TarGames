import AudioToolbox
import Foundation
import SwiftUI
import BeeKingdomCore

/// Online play for the whole app: the transport (Game Center, or the simulator test link), the
/// list of this player's online games, and the one open on screen.
@MainActor @Observable
final class OnlineHub {
    let transport: MatchTransport
    private(set) var matches: [MatchRecord] = []
    private(set) var loading = false
    private(set) var problem: String?
    /// The online game on screen.
    var open: OnlineGame?
    /// Bumped when it becomes this player's turn in any game (sound and haptic).
    private(set) var yourTurnTick = 0
    private var listening = false
    private let cards: CardSet

    init(cards: CardSet) {
        self.cards = cards
        #if DEBUG && targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-localOnline") {
            let name = i + 1 < args.count && !args[i + 1].hasPrefix("-") ? args[i + 1] : UIDevice.current.name
            transport = LocalTransport(playerName: name)
            return
        }
        #endif
        let gc = GameCenterTransport()
        gc.onSignInScreen = { vc in
            // Game Center's own sign-in sheet, over whatever is on screen.
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            var top = scene?.keyWindow?.rootViewController
            while let next = top?.presentedViewController { top = next }
            top?.present(vc, animated: true)
        }
        transport = gc
    }

    var isSignedIn: Bool { transport.isSignedIn }

    /// Signs in and listens for turns. Called once when the app starts.
    func start() async {
        await transport.signIn()
        // Sudoku and Trail's leaderboard name, when this phone hasn't got one yet
        TGPlayer.fromGameCenter()
        guard !listening else { return }
        listening = true
        await refresh()
        Task { [weak self] in
            guard let events = self?.transport.events else { return }
            for await event in events { self?.handle(event) }
        }
        // Back from the background: turns may have been taken, or timed out, while the app was
        // away and its turn events missed, so load the games again.
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) {
                await self?.refresh()
            }
        }
        #if DEBUG
        await debugStart()
        #endif
    }

    #if DEBUG
    /// Testing: `-autoStart N -autoCode CCCC` starts an N-player game with that code (`-watches`
    /// to follow with watches);
    /// `-autoJoin NCCCC` joins it; `-autoOpen` opens the first online game.
    private func debugStart() async {
        let args = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        do {
            if let n = value("-autoStart").flatMap(Int.init), let code = value("-autoCode").flatMap(Int.init) {
                let record = try await transport.findMatch(players: n, code: code)
                remember(record)
                open(record, startingHive: "amber", watches: args.contains("-watches"))
            } else if let joined = value("-autoJoin"), let parsed = JoinCode.parse(joined) {
                try await join(code: parsed.code, players: parsed.players)
            } else if args.contains("-autoOpen"), let first = matches.first {
                open(first)
            }
        } catch {
            print("Debug start failed: \(error)")
        }
    }
    #endif

    func refresh() async {
        guard transport.isSignedIn else { matches = OnlineCache.load(); return }
        loading = true
        defer { loading = false }
        do {
            let loaded = try await transport.loadMatches()
            // Games everyone agreed to end come off the list.
            for r in loaded where Self.endedEarly(r) { erase(r.id) }
            let removed = Self.removed
            matches = loaded.filter { !Self.endedEarly($0) && !removed.contains($0.id) }.sorted(by: Self.order)
            OnlineCache.save(matches)
            problem = nil
            // The game on screen too, unless it's in the middle of sending a move.
            if let open, !open.sending, let r = matches.first(where: { $0.id == open.id }), r != open.record {
                open.update(r)
            }
        } catch {
            problem = error.localizedDescription
            if matches.isEmpty { matches = OnlineCache.load() }
        }
    }

    /// Games waiting on this phone first, then the others; finished ones last.
    private static func order(_ a: MatchRecord, _ b: MatchRecord) -> Bool {
        func rank(_ r: MatchRecord) -> Int { r.isOver ? 2 : r.isLocalTurn ? 0 : 1 }
        return rank(a) < rank(b)
    }

    private func handle(_ event: MatchEvent) {
        let record: MatchRecord
        switch event {
        case .updated(let r, _), .ended(let r), .opened(let r), .sideMove(let r): record = r
        }
        // Everyone agreed to end it: close it and take it off the list, ready for a new game.
        if Self.endedEarly(record) { erase(record.id); return }
        if Self.removed.contains(record.id) { return }
        if let i = matches.firstIndex(where: { $0.id == record.id }) { matches[i] = record } else { matches.insert(record, at: 0) }
        matches.sort(by: Self.order)
        OnlineCache.save(matches)
        if let open, open.id == record.id {
            open.update(record)
        } else if case .opened = event {
            open(record)
        }
        // A watch change from another phone isn't a turn: no sound, nothing to open.
        if case .sideMove = event { return }
        if record.isLocalTurn && !record.isOver {
            if case .updated(_, let becameActive) = event, becameActive, open?.id != record.id {
                // The player tapped the notification: take them to that game.
                open(record)
            }
            yourTurnTick += 1
            playTurnSound()
        }
    }

    private static func endedEarly(_ r: MatchRecord) -> Bool {
        !r.data.isEmpty && (try? OnlineMatch.decoded(from: r.data))?.isEndedEarly == true
    }

    /// Closes a game everyone agreed to end and removes it from this player's games.
    private func erase(_ id: String) {
        if open?.id == id { open = nil }
        matches.removeAll { $0.id == id }
        OnlineCache.save(matches)
        Task { try? await transport.remove(id) }
    }

    func playTurnSound() {
        Sound.turn.play()
    }

    // MARK: - Starting and joining

    func open(_ record: MatchRecord, startingHive: String? = nil, followEachDie: Bool = true, watches: Bool = false) {
        let game = OnlineGame(record: record, transport: transport, cards: cards, startingHive: startingHive,
                              startingFollowEachDie: followEachDie, startingWatches: watches)
        game.onErased = { [weak self] in self?.erase(record.id) }
        open = game
    }

    /// A new game, with a code for the others to join with.
    func startWithCode(players: Int, hive: String, followEachDie: Bool, watches: Bool = false) async throws -> Int {
        let code = Int.random(in: 1000...9999)
        let record = try await transport.findMatch(players: players, code: code)
        remember(record)
        open(record, startingHive: hive, followEachDie: followEachDie, watches: watches)
        return code
    }

    func join(code: Int, players: Int) async throws {
        let record = try await transport.findMatch(players: players, code: code)
        remember(record)
        open(record)
    }

    /// A game started from Game Center's invite screen.
    func started(_ record: MatchRecord, hive: String, followEachDie: Bool, watches: Bool = false) {
        remember(record)
        open(record, startingHive: hive, followEachDie: followEachDie, watches: watches)
    }

    private func remember(_ record: MatchRecord) {
        matches.removeAll { $0.id == record.id }
        matches.insert(record, at: 0)
        OnlineCache.save(matches)
    }

    /// Takes a game off this player's list. An unfinished one is left first (the others carry
    /// on and the game passes for this seat). If Game Center won't let go of it, it stays hidden.
    func remove(_ record: MatchRecord) async {
        matches.removeAll { $0.id == record.id }
        Self.removed.insert(record.id)
        OnlineCache.save(matches)
        if open?.id == record.id { open = nil }
        if !record.isOver { await leave(record) }
        try? await transport.remove(record.id)
    }

    /// Leaves an unfinished game: on this player's turn, passing what's left of it on.
    private func leave(_ r: MatchRecord) async {
        var data: Data?
        var next: Int?
        if r.isLocalTurn, let seat = r.localSeat {
            if !r.data.isEmpty, var m = try? OnlineMatch.decoded(from: r.data) {
                var host = OnlineHost(engine: Engine(cards: cards), match: m)
                while host.match.state.decider == seat, host.passIfLate(now: .distantFuture) {}
                m = host.match
                data = try? m.encoded()
                next = m.state.decider
            } else {
                // Not set up yet: hand it on as it is.
                data = r.data
                next = (seat + 1) % max(1, r.participants.count)
            }
        }
        try? await transport.quit(r.id, data: data, nextSeat: next)
    }

    /// Games removed on this phone, kept off the list even if Game Center still sends them.
    private static var removed: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "bee-online-removed") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "bee-online-removed") }
    }

    /// One line about a game, for the list.
    func summary(_ r: MatchRecord) -> (title: String, detail: String) {
        let match = r.data.isEmpty ? nil : try? OnlineMatch.decoded(from: r.data)
        let names = match?.names ?? r.participants.map { $0.name ?? "?" }
        let others = names.enumerated().filter { $0.offset != r.localSeat }.map(\.element)
        let title = "With " + ListFormatter.localizedString(byJoining: others)
        if match?.isEndedEarly == true { return (title, "Ended early · everyone agreed") }
        if r.isOver {
            if let result = match?.state.result {
                return (title, "Finished · won by " + ListFormatter.localizedString(byJoining: result.winners.map { names[$0] }))
            }
            return (title, "Finished")
        }
        if let vote = match?.endVote, let seat = r.localSeat, !vote.agreed.contains(seat) {
            return (title, "\(names[vote.proposer]) wants to end it")
        }
        if r.isLocalTurn { return (title, "Your move") }
        if let seat = r.currentSeat { return (title, "Waiting for \(names.indices.contains(seat) ? names[seat] : "a player")") }
        return (title, "Waiting for players")
    }
}

/// The online games as last seen, so the list shows something when Game Center can't be reached.
/// This is the online games' own saved slot; pass-and-play and solo keep theirs.
enum OnlineCache {
    private struct Entry: Codable {
        var id: String, data: Data, participants: [MatchParticipant], currentSeat: Int?, isOver: Bool, code: Int?
    }

    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("bee-kingdom-online.json")
    }

    static func save(_ records: [MatchRecord]) {
        let entries = records.map { Entry(id: $0.id, data: $0.data, participants: $0.participants, currentSeat: $0.currentSeat, isOver: $0.isOver, code: $0.code) }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(entries).write(to: url, options: .atomic)
    }

    static func load() -> [MatchRecord] {
        guard let data = try? Data(contentsOf: url), let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return entries.map { MatchRecord(id: $0.id, data: $0.data, participants: $0.participants, currentSeat: $0.currentSeat, isOver: $0.isOver, code: $0.code) }
    }
}
