import SwiftUI

// Flutterby online, through Game Center's turn-based matches: the same transport as Bee Kingdom's
// and Glass Points', with a player group of its own so the games never match players together.
// People only, 2 to 6. The phone holding the turn replays the match, plays, and passes the turn
// on; Game Center keeps the game between turns, sends the notifications, and passes a turn on
// after 48 hours (that player is then out). See FlutterbyOnlineMatch for what's saved.
//
// Testing in the simulator: start the app with -localOnline [Name] and the games go through a
// folder on the Mac instead; ios/flutterby-online-peer.sh plays the other seats.

@MainActor @Observable
final class FlutterbyOnline {
    static let shared = FlutterbyOnline()

    let transport: MatchTransport
    /// This player's Flutterby games, the ones waiting on them first.
    private(set) var games: [MatchRecord] = []
    private(set) var loading = false
    private(set) var problem: String?
    /// Told when a game changes (a turn arrived, someone joined or left).
    var onUpdate: ((MatchRecord) -> Void)?
    /// A game the player asked for by tapping Game Center's notification, until it's on screen.
    var wanted: MatchRecord?
    private var started = false

    private init() {
        #if DEBUG && targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-localOnline") {
            let name = i + 1 < args.count && !args[i + 1].hasPrefix("-") ? args[i + 1] : UIDevice.current.name
            transport = LocalTransport(playerName: name)
            return
        }
        #endif
        transport = GameCenterTransport()
    }

    var isSignedIn: Bool { transport.isSignedIn }
    var canInvite: Bool { transport.canInvite }

    /// Game Center's player group for a game of this many: Flutterby's own ("FB" and the count).
    static func group(players: Int) -> Int { 0x464200 + players }

    func start() async {
        guard !started else { return }
        started = true
        await transport.signIn()
        Task { [weak self] in
            guard let events = self?.transport.events else { return }
            for await event in events { self?.handle(event) }
        }
        await refresh()
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) {
                await self?.refresh()
            }
        }
    }

    func refresh() async {
        guard transport.isSignedIn else { return }
        loading = true
        defer { loading = false }
        do {
            let all = try await transport.loadMatches()
            games = all.filter { FlutterbyOnlineMatch.isFlutterby($0.data) }
            sort()
            problem = nil
            for g in games { onUpdate?(g) }
        } catch {
            problem = error.localizedDescription
        }
    }

    private func handle(_ event: MatchEvent) {
        switch event {
        case .signedIn:
            Task { await refresh() }
        case .updated(let r, _), .ended(let r), .opened(let r):
            guard FlutterbyOnlineMatch.isFlutterby(r.data) else { return }
            keep(r)
            onUpdate?(r)
            if case .updated(_, becameActive: true) = event {
                // They tapped the notification: take them to that game, wherever the app was.
                wanted = r
                UserDefaults.standard.set(TGGame.flutterby.rawValue, forKey: "tg-game")
            }
        }
    }

    private func keep(_ r: MatchRecord) {
        if let i = games.firstIndex(where: { $0.id == r.id }) { games[i] = r } else { games.append(r) }
        sort()
    }

    private func sort() {
        games.sort { a, b in
            func rank(_ r: MatchRecord) -> Int { r.isOver ? 2 : r.isLocalTurn ? 0 : 1 }
            if rank(a) != rank(b) { return rank(a) < rank(b) }
            let ta = a.participants.compactMap(\.lastTurn).max() ?? .distantPast
            let tb = b.participants.compactMap(\.lastTurn).max() ?? .distantPast
            return ta > tb
        }
    }

    var yourTurns: Int { games.filter { $0.isLocalTurn && !$0.isOver }.count }

    // MARK: Starting

    /// Finds players through Game Center: a game someone else started that's waiting for a
    /// player, or a new one this phone starts and plays first in.
    func findPlayers(_ players: Int) async throws -> MatchRecord {
        let r = try await transport.findMatch(players: players, code: Self.group(players: players))
        return try await claimed(r, players: players)
    }

    /// A match from Game Center's invite screen.
    func invited(_ r: MatchRecord, players: Int) async throws -> MatchRecord {
        try await claimed(r, players: players)
    }

    /// A brand-new match gets Flutterby's data at once, so it's never an empty match that
    /// Bee Kingdom might take for one of its own.
    private func claimed(_ r: MatchRecord, players: Int) async throws -> MatchRecord {
        var r = r
        if r.data.isEmpty, r.isLocalTurn {
            let data = FlutterbyOnlineMatch(players: max(2, min(FlutterbyGame.most, r.participants.count))).encoded()
            try await transport.save(data, in: r.id)
            r.data = data
        }
        keep(r)
        return r
    }

    // MARK: Turns

    /// Sends the game on: to whoever plays next, or as finished.
    func send(_ match: FlutterbyOnlineMatch, game: FlutterbyGame, in r: MatchRecord, mover: String) async throws -> MatchRecord {
        let data = match.encoded()
        var r = r
        r.data = data
        if game.isOver {
            try await transport.end(data, in: r.id, winners: game.winners)
            r.isOver = true
            r.currentSeat = nil
        } else {
            try await transport.pass(data, in: r.id, to: game.turn, timeout: FlutterbyOnlineMatch.turnLimit,
                                     message: "\(Self.news(game, mover: mover)) Your turn in Flutterby.")
            r.currentSeat = game.turn
        }
        keep(r)
        return r
    }

    /// What the next player's notification says happened: "Sam scored 12."
    private static func news(_ game: FlutterbyGame, mover: String) -> String {
        switch game.history.last(where: { $0.kind != .skipped }) {
        case let e? where e.kind == .played: "\(mover) scored \(e.points)."
        case let e? where e.kind == .swapped: "\(mover) swapped tiles."
        default: "Someone left the game."
        }
    }

    func reload(_ id: String) async throws -> MatchRecord {
        let r = try await transport.reload(id)
        keep(r)
        return r
    }

    /// The seats of players who have left the match.
    static func left(_ r: MatchRecord) -> Set<Int> { Set(r.participants.indices.filter { r.participants[$0].status == .left }) }

    /// Leaves a game still going: if this phone holds the turn, it's out and the turn goes on.
    func leave(_ r: MatchRecord) async throws {
        if r.isLocalTurn, let seat = r.localSeat {
            if var m = try? FlutterbyOnlineMatch.decoded(r.data), let game = m.leave(localSeat: seat, left: Self.left(r)) {
                if game.isOver {
                    // only one player is left, so that's the end of it, and they win
                    try await transport.end(m.encoded(), in: r.id, winners: game.winners)
                } else {
                    try await transport.quit(r.id, data: m.encoded(), nextSeat: game.turn)
                }
            } else {
                // a game this version can't read: pass it on as it is (Game Center wants a next player)
                try await transport.quit(r.id, data: r.data, nextSeat: (seat + 1) % max(1, r.participants.count))
            }
        } else {
            try await transport.quit(r.id, data: nil, nextSeat: nil)
        }
        try? await transport.remove(r.id)
        games.removeAll { $0.id == r.id }
    }

    /// Takes a finished game off the list.
    func remove(_ r: MatchRecord) async throws {
        try await transport.remove(r.id)
        games.removeAll { $0.id == r.id }
    }

    func inviteScreen(players: Int, onMatch: @escaping (MatchRecord) -> Void, onCancel: @escaping () -> Void) -> UIViewController? {
        guard let gc = transport as? GameCenterTransport else { return nil }
        return gc.inviteScreen(players: players, message: "Come play Flutterby with me!",
                               group: Self.group(players: players), onMatch: onMatch, onCancel: onCancel)
    }
}
