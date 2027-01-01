import Foundation
import SwiftUI
import UserNotifications
import BeeKingdomCore

/// Online play for the whole app: the transport (Game Center, or the simulator test link), this
/// player's online games, the one open on screen, and notifications.
@MainActor @Observable
final class OnlineHub {
    let transport: MatchTransport
    /// This player's online games, waiting on you first.
    private(set) var games: [OnlineGame] = []
    private(set) var loading = false
    private(set) var problem: String?
    var open: OnlineGame? {
        didSet {
            guard oldValue !== open else { return }
            oldValue?.stopWatching()
            open?.startWatching()
        }
    }
    private let cards: CardSet
    private var started = false
    /// This phone's push token (hex), once iOS has given one, for the watch server.
    private var deviceToken: String?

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
        transport = GameCenterTransport()
    }

    var isSignedIn: Bool { transport.isSignedIn }

    /// Called once when the app starts: signs in, listens for turns, and keeps the games fresh.
    func start() async {
        guard !started else { return }
        started = true
        // The games saved for the server-log version (Dec 8 to 10) can't carry on: drop them.
        if let docs = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(at: docs.appendingPathComponent("bee-kingdom-online", isDirectory: true))
        }
        for r in OnlineCache.load() { add(r) }
        sort()
        if await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized {
            UIApplication.shared.registerForRemoteNotifications()
        }
        await transport.signIn()
        Task { [weak self] in
            guard let events = self?.transport.events else { return }
            for await event in events { self?.handle(event) }
        }
        await refresh()
        // Back from the background: turns may have been taken, or timed out, while the app was
        // away and their turn events missed, so load the games again.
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
    /// Testing: `-autoStart N -autoCode CCCC` starts an N-player game with that code; `-autoJoin
    /// NCCCC` joins it; `-autoOpen` opens the first online game. `-shortLimits`: turns wait 45 s.
    private func debugStart() async {
        let args = ProcessInfo.processInfo.arguments
        func value(_ flag: String) -> String? { args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        do {
            if let n = value("-autoStart").flatMap(Int.init), let code = value("-autoCode").flatMap(Int.init) {
                let record = try await transport.findMatch(players: n, code: code)
                started(record, hive: "amber")
            } else if let joined = value("-autoJoin"), let parsed = JoinCode.parse(joined) {
                try await join(code: parsed.code, players: parsed.players)
            } else if args.contains("-autoOpen"), let first = games.first {
                open = first
            }
        } catch {
            print("Online test start failed: \(error)")
        }
    }
    #endif

    /// Loads every game again from Game Center, and each one's watches and news.
    func refresh() async {
        guard transport.isSignedIn else { return }
        loading = true
        defer { loading = false }
        do {
            let loaded = try await transport.loadMatches()
            let removed = Self.removed
            // Glass Points and Flutterby games share the Game Center list; they have hubs of their own
            for r in loaded where !removed.contains(r.id) && GlassOnlineMatch.isBeeKingdom(r.data) {
                if let g = games.first(where: { $0.id == r.id }) { if !g.sending { g.update(r) } } else { add(r) }
            }
            // Gone from Game Center (removed on another device, say).
            let ids = Set(loaded.filter { GlassOnlineMatch.isBeeKingdom($0.data) }.map(\.id))
            games.removeAll { !ids.contains($0.id) && $0 !== open }
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
        await withTaskGroup(of: Void.self) { group in
            for g in games where !g.isFinished && g !== open {
                group.addTask { await g.refreshWatchServer() }
            }
        }
        sort()
    }

    private func handle(_ event: MatchEvent) {
        let record: MatchRecord
        switch event {
        case .updated(let r, _), .ended(let r), .opened(let r): record = r
        case .signedIn:
            Task { await refresh() }
            return
        }
        if Self.removed.contains(record.id) || !GlassOnlineMatch.isBeeKingdom(record.data) { return }
        let wasMyTurn = games.first(where: { $0.id == record.id })?.record.isLocalTurn ?? false
        if case .updated(_, let becameActive) = event, !becameActive, record.isLocalTurn, !wasMyTurn,
           !record.isOver, UIApplication.shared.applicationState != .active {
            notifyTurn(record)
        }
        let g: OnlineGame
        if let known = games.first(where: { $0.id == record.id }) {
            g = known
            if !g.sending { g.update(record) }
        } else {
            g = add(record)
        }
        sort()
        if case .opened = event { open = g }
        if case .updated(_, let becameActive) = event, becameActive, record.isLocalTurn, open !== g {
            // The player tapped Game Center's notification: take them to that game.
            UserDefaults.standard.set(TGGame.bees.rawValue, forKey: "tg-game")
            open = g
        }
    }

    @discardableResult
    private func add(_ r: MatchRecord, startingHive: String? = nil) -> OnlineGame {
        let g = OnlineGame(record: r, transport: transport, cards: cards, startingHive: startingHive)
        g.deviceToken = deviceToken
        g.onChange = { [weak self] in self?.changed() }
        g.onErased = { [weak self, weak g] in
            guard let self, let g else { return }
            // Everyone agreed to end it: close it and take it off the list, ready for a new game.
            Task { @MainActor in self.forget(g) }
        }
        g.onMoved = { [weak self, weak g] code in
            guard let self, let g else { return }
            Task { @MainActor in await self.follow(g, to: code) }
        }
        games.append(g)
        return g
    }

    /// A game changed: the list's order, the saved copy and the badge.
    private func changed() {
        sortSoon?.cancel()
        sortSoon = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(50))
            self?.sort()
        }
    }
    private var sortSoon: Task<Void, Never>?

    private func sort() {
        games.sort { $0.rank < $1.rank }
        OnlineCache.save(games.map(\.transportRecord))
        updateBadge()
    }

    /// The number on the app icon: how many online games are waiting on this player.
    private func updateBadge() {
        let waiting = games.filter { $0.rank == 0 }.count
        guard waiting != shownBadge else { return }
        shownBadge = waiting
        UNUserNotificationCenter.current().setBadgeCount(waiting)
    }
    private var shownBadge: Int?

    // MARK: - Starting and joining

    /// A new game, with a code for the others to join with.
    func startWithCode(players: Int, hive: String) async throws -> Int {
        let code = Int.random(in: 1000...9999)
        let record = try await transport.findMatch(players: players, code: code)
        started(record, hive: hive)
        return code
    }

    func join(code: Int, players: Int) async throws {
        let record = try await findWaiting(code: code, players: players)
        askForNotifications()
        if let g = games.first(where: { $0.id == record.id }) { g.update(record); open = g; return }
        open = add(record)
        sort()
    }

    /// The game waiting for players with `code`. If there's none, Game Center starts a new one
    /// instead, with this player alone in it: that one is closed again and it says so.
    private func findWaiting(code: Int, players: Int) async throws -> MatchRecord {
        let record = try await transport.findMatch(players: players, code: code)
        let alone = record.participants.allSatisfy { $0.isLocal || $0.playerID == nil }
        if record.data.isEmpty, record.isLocalTurn, alone {
            try? await transport.end(Data(), in: record.id, winners: [])
            try? await transport.remove(record.id)
            throw MatchTransportError.failed("No game is waiting for that code right now. A game lets someone join while it's their turn to play, so try again in a little while.")
        }
        return record
    }

    // MARK: - Letting a player who left back in

    /// How long a moved game waits for the player coming back before it carries on without them
    /// (they can still join when their turn comes round).
    static let rejoinWait: TimeInterval = 20 * 60

    /// Someone left `g` (removed it by mistake, say): moves the game to a new match they can join
    /// with a code, since Game Center never lets a player who quit back into the same one. Only
    /// the phone holding the game can, so nobody plays on in the old match meanwhile. Opens the
    /// new game, which shows the code to send them. The others still in follow by themselves.
    func bringBack(_ g: OnlineGame) async throws {
        guard g.canBringBack else { throw MatchTransportError.notYourTurn }
        let n = g.record.participants.count
        let code = Int.random(in: 1000...9999)
        let shown = JoinCode.text(players: n, code: code)
        guard let carried = g.copyForReturn(code: shown) else { throw MatchTransportError.notYourTurn }
        let record = try await transport.findMatch(players: n, code: code)
        guard record.data.isEmpty, record.isLocalTurn else {
            throw MatchTransportError.failed("Game Center couldn't start a new game for that. Try again.")
        }
        // Game Center lets someone join only while the turn is with a free place, so it goes there
        // at once: the first to join with the code brings it back to whoever is deciding.
        guard let free = record.participants.firstIndex(where: { !$0.isLocal && $0.playerID == nil }) else {
            throw MatchTransportError.failed("Game Center couldn't start a new game for that. Try again.")
        }
        let returning = g.leftSeats.map { g.session.names[$0] }
        try await transport.pass(carried.encoded(), in: record.id, to: free, timeout: Self.rejoinWait,
                                 message: "\(ListFormatter.localizedString(byJoining: returning)), come back to Bee Kingdom.")
        let fresh = (try? await transport.reload(record.id)) ?? record
        Self.removed.insert(g.id)
        await g.leave(movedTo: shown)
        forget(g)
        games.removeAll { $0.id == fresh.id }
        let moved = add(fresh)
        sort()
        openAfterClosing(moved)
    }

    /// Opens `g` in place of the game on screen. The screen holding the old game has to close
    /// first: swapped while it's up, it closes and takes the new one with it.
    private func openAfterClosing(_ g: OnlineGame) {
        open = nil
        Task { @MainActor [weak self, weak g] in
            try? await Task.sleep(for: .milliseconds(700))
            guard let self, let g, self.open == nil, self.games.contains(where: { $0 === g }) else { return }
            self.open = g
        }
    }

    /// Another phone moved `g` to a new match: join that one in its place.
    private func follow(_ g: OnlineGame, to code: String) async {
        guard !following.contains(g.id), let parsed = JoinCode.parse(code) else { return }
        following.insert(g.id)
        defer { following.remove(g.id) }
        let wasOpen = open === g
        do {
            let record = try await findWaiting(code: parsed.code, players: parsed.players)
            Self.removed.insert(g.id)
            await g.leave(movedTo: code)
            forget(g)
            let moved = games.first { $0.id == record.id } ?? add(record)
            sort()
            if wasOpen { openAfterClosing(moved) }
        } catch {
            // Not open to join right now: the list says where it went, and the next refresh tries again.
            print("Couldn't follow the moved game yet: \(error.localizedDescription)")
        }
    }
    private var following: Set<String> = []

    /// A game started from Game Center's invite screen, or with a code.
    func started(_ record: MatchRecord, hive: String) {
        askForNotifications()
        games.removeAll { $0.id == record.id }
        let g = add(record, startingHive: hive)
        sort()
        open = g
    }

    /// Takes a game off this player's list. An unfinished one is left first (the others carry
    /// on and the game is played for this seat). If Game Center won't let go of it, it stays hidden.
    func remove(_ g: OnlineGame) async {
        Self.removed.insert(g.id)
        forget(g)
        if let code = g.match?.movedTo { await g.leave(movedTo: code) } else if !g.isFinished { await g.quit() }
        try? await transport.remove(g.id)
    }

    private func forget(_ g: OnlineGame) {
        if open === g { open = nil }
        games.removeAll { $0 === g }
        WatchServer.forget(g.id)
        Task { try? await transport.remove(g.id) }
        sort()
    }

    func open(id: String) {
        if let g = games.first(where: { $0.id == id }) { open = g }
    }

    /// A game waiting on this phone, for the Play screen's "Your move" button.
    var waitingOnMe: OnlineGame? { games.first { $0.rank == 0 } }

    /// Games removed on this phone, kept off the list even if Game Center still sends them.
    private static var removed: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "bee-online-removed") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "bee-online-removed") }
    }

    // MARK: - Notifications

    /// Asks once to show notifications (when the first online game starts), then registers.
    /// The watch server's news needs it, and so does the app's own "your turn" (`notifyTurn`).
    func askForNotifications() {
        Task { await requestNotifications() }
    }

    func requestNotifications() async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if granted { UIApplication.shared.registerForRemoteNotifications() }
    }

    /// iOS gave this phone a push token: every game's seat on the watch server learns it.
    func gotDeviceToken(_ token: Data) {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        guard hex != deviceToken else { return }
        deviceToken = hex
        Task {
            for g in games where !g.isFinished { await g.register(token: hex) }
        }
    }

    /// It just became this player's turn while the app was running but not on screen. Game Center
    /// can then hand the turn to the app instead of showing its own banner (seen with build 10:
    /// only the icon number changed), so the app shows the "your turn" notification itself.
    /// Tapping it opens the game (`AppDelegate`).
    private func notifyTurn(_ r: MatchRecord) {
        let m = r.data.isEmpty ? nil : try? OnlineMatch.decoded(from: r.data)
        let name = transport.playerName
        let content = UNMutableNotificationContent()
        content.title = "Bee Kingdom"
        if let m, case .choosingMission = m.state.phase {
            content.body = "\(name), pick your secret mission in Bee Kingdom."
        } else {
            content.body = "\(name), it's your turn in Bee Kingdom."
        }
        content.sound = .default
        content.threadIdentifier = r.id
        content.userInfo = ["match": r.id]
        let request = UNNotificationRequest(identifier: "turn-\(r.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    /// A watch-server notification arrived while the app is open: fresh news for that game.
    /// Returns whether to show it (not when that game is already on screen).
    func notified(match: String?) -> Bool {
        guard let match, let g = games.first(where: { $0.id == match }) else { return true }
        // It may be "your turn" from the server: the game itself is loaded again too.
        Task { await g.reload(); await g.refreshWatchServer() }
        return open !== g
    }
}

/// The online games as last seen, so the list shows something when Game Center can't be reached.
/// This is the online games' own saved slot; pass-and-play and solo keep theirs.
enum OnlineCache {
    static var url: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("bee-kingdom-online.json")
    }

    static func save(_ records: [MatchRecord]) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(records).write(to: url, options: .atomic)
    }

    static func load() -> [MatchRecord] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([MatchRecord].self, from: data)) ?? []
    }
}
