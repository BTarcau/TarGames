import Foundation
import SwiftUI
import UserNotifications
import GameKit
import BeeKingdomCore

/// Online play for the whole app: this phone's online games, the one open on screen, starting and
/// joining games, and notifications.
@MainActor @Observable
final class OnlineHub {
    /// This phone's online games, waiting on you first.
    private(set) var games: [OnlineGame] = []
    private(set) var loading = false
    private(set) var problem: String?
    /// The online game on screen.
    var open: OnlineGame? {
        didSet {
            guard oldValue !== open else { return }
            oldValue?.stopWatching()
            open?.startWatching()
        }
    }
    private let cards: CardSet
    private var started = false
    /// This phone's push token (hex), once iOS has given one.
    private var deviceToken: String?
    /// The Game Center player this phone has signed up for invites as, this launch.
    private var invitablePlayer: String?
    /// A game a Game Center friend invited this phone to (its code), from a tapped notification:
    /// the online lobby opens with it.
    var invitedTo: String?

    init(cards: CardSet) {
        self.cards = cards
        for saved in OnlineSaves.load() { add(saved.seat, saved.game, saved.entries) }
        // The list kept for Game Center's matches, before online games had their own server.
        try? FileManager.default.removeItem(at: OnlineSaves.folder.deletingLastPathComponent().appendingPathComponent("bee-kingdom-online.json"))
        sort()
    }

    /// Called once when the app starts: loads the games and keeps them fresh while the app is open.
    func start() async {
        guard !started else { return }
        started = true
        if !games.isEmpty {
            askForNotifications()
        } else if await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .authorized {
            // Already allowed: a fresh token each launch, so Game Center friends can invite this phone.
            UIApplication.shared.registerForRemoteNotifications()
        }
        await refresh()
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) {
                await self?.refresh()
            }
        }
        // The list on the Play screen stays fresh too (the open game listens on its own).
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard let self, UIApplication.shared.applicationState == .active else { continue }
                await self.refresh(skipOpen: true)
            }
        }
        #if DEBUG
        await debugStart()
        #endif
    }

    #if DEBUG
    /// Testing: `-autoStart N -autoCode CCCCCC` starts an N-player game with that code (`-watches`
    /// to follow with watches); `-autoJoin CCCCCC` joins it with the first free hive; `-autoOpen`
    /// opens the first online game. `-shortLimits`: follows wait 20 s and turns 45 s. `-invitedTo
    /// CCCCCC` acts as if a friend's invite to that game was tapped.
    private func debugStart() async {
        let args = ProcessInfo.processInfo.arguments
        func value(_ name: String) -> String? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
        let name = value("-onlineName") ?? OnlineName.current
        do {
            if let n = value("-autoStart").flatMap(Int.init) {
                let short = args.contains("-shortLimits")
                try await start(BeeServer.NewGame(players: n, followEachDie: !args.contains("-afterTurn"), watches: args.contains("-watches"),
                                                  name: name, hive: "amber", followSeconds: short ? 20 : nil, turnSeconds: short ? 45 : nil,
                                                  code: value("-autoCode")))
            } else if let code = value("-autoJoin") {
                var game: BeeServer.Game?
                for _ in 0..<20 {
                    if let g = try? await lookUp(code) { game = g; break }
                    try? await Task.sleep(for: .seconds(1))
                }
                guard let game else { return }
                let free = cards.hives.map(\.id).first { h in !game.seats.contains { $0.hive == h } } ?? "clover"
                try await join(code: code, name: name, hive: free)
            } else if let code = value("-invitedTo") {
                invitedTo = code
            } else if args.contains("-autoOpen"), let first = games.first {
                open = first
            }
        } catch {
            print("Debug start failed: \(error)")
        }
    }
    #endif

    /// Fetches what's new in every game.
    func refresh(skipOpen: Bool = false) async {
        guard !games.isEmpty else { return }
        loading = true
        defer { loading = false }
        await withTaskGroup(of: Void.self) { group in
            // Finished games don't change any more.
            for g in games where !(skipOpen && g === open) && (!g.isFinished || g === open) {
                group.addTask { await g.refresh() }
            }
        }
        sort()
    }

    private func sort() {
        games.sort { $0.rank < $1.rank }
        updateBadge()
        noteRecentPlayers()
    }

    // MARK: - Recent players

    /// People this phone has played online with, most recent first, to invite again without a
    /// code. Only those whose phone proved their Game Center player; kept after games are removed.
    private(set) var recentPlayers: [RecentPlayer] = RecentPlayer.load()

    private func noteRecentPlayers() {
        let me = GKLocalPlayer.local.isAuthenticated ? GKLocalPlayer.local.teamPlayerID : nil
        var byPlayer = Dictionary(recentPlayers.map { ($0.player, $0) }, uniquingKeysWith: { a, _ in a })
        for g in games {
            let when = g.game.created / 1000
            for (i, s) in g.game.seats.enumerated() where i != g.seat.seat {
                guard let p = s.player, p != me else { continue }
                if let known = byPlayer[p], known.last > when { continue }
                byPlayer[p] = RecentPlayer(player: p, name: s.name, last: when)
            }
        }
        let list = Array(byPlayer.values.sorted { $0.last > $1.last }.prefix(12))
        guard list != recentPlayers else { return }
        recentPlayers = list
        RecentPlayer.save(list)
    }


    /// The number on the app icon: how many online games are waiting on this player's move.
    private func updateBadge() {
        let waiting = games.filter(\.waitsOnMe).count
        guard waiting != shownBadge else { return }
        shownBadge = waiting
        UNUserNotificationCenter.current().setBadgeCount(waiting)
    }
    /// The number last put on the icon (nil: not yet this launch, so the first update always sets it).
    private var shownBadge: Int?

    // MARK: - Starting and joining

    /// Starts a new game and opens it. Returns its code, for the others to join with.
    @discardableResult
    func start(_ new: BeeServer.NewGame) async throws -> String {
        OnlineName.current = new.name
        let (seat, game) = try await BeeServer.create(new)
        let g = add(seat, game, [])
        save(g)
        sort()
        open = g
        askForNotifications()
        await register(seat)
        return seat.code
    }

    /// The game with this code, to see who's in it before joining.
    func lookUp(_ code: String) async throws -> BeeServer.Game {
        try await BeeServer.fetch(code, since: Int.max / 2).0
    }

    func join(code: String, name: String, hive: String) async throws {
        if let mine = games.first(where: { $0.id == code }) { open = mine; return }
        OnlineName.current = name
        let (seat, game) = try await BeeServer.join(code: code, name: name, hive: hive)
        let g = add(seat, game, [])
        save(g)
        sort()
        open = g
        askForNotifications()
        await register(seat)
        await g.refresh()
    }

    @discardableResult
    private func add(_ seat: BeeServer.Seat, _ game: BeeServer.Game, _ entries: [OnlineEntry]) -> OnlineGame {
        let g = OnlineGame(seat: seat, game: game, entries: entries, cards: cards)
        g.onChange = { [weak self, weak g] in
            guard let self, let g else { return }
            self.save(g)
            self.sort()
        }
        g.onErased = { [weak self, weak g] in
            guard let self, let g else { return }
            // Everyone agreed to end it: close it and take it off the list, ready for a new game.
            Task { @MainActor in self.forget(g) }
        }
        games.append(g)
        return g
    }

    /// Takes a game off this phone's list. An unfinished one is left first: the others carry on
    /// and it's played for this seat.
    func remove(_ g: OnlineGame) async {
        if !g.isFinished { await g.quit() }
        forget(g)
    }

    private func forget(_ g: OnlineGame) {
        if open === g { open = nil }
        games.removeAll { $0 === g }
        OnlineSaves.delete(g.id)
        updateBadge()
    }

    private func save(_ g: OnlineGame) {
        guard games.contains(where: { $0 === g }) else { return }
        OnlineSaves.save(.init(seat: g.seat, game: g.game, entries: g.entries))
    }

    func open(code: String) {
        if let g = games.first(where: { $0.id == code }) { open = g }
    }

    /// A game waiting on this phone, for the Play screen's "Your move" button.
    var waitingOnMe: OnlineGame? { games.first { $0.waitsOnMe } }

    // MARK: - Notifications

    /// Asks once to show notifications (when the first online game starts), then registers.
    func askForNotifications() {
        Task { await requestNotifications() }
    }

    /// The same, waiting for the answer.
    func requestNotifications() async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if granted { UIApplication.shared.registerForRemoteNotifications() }
    }

    /// iOS gave this phone a push token: every game's server learns it.
    func gotDeviceToken(_ token: Data) {
        let hex = token.map { String(format: "%02x", $0) }.joined()
        guard hex != deviceToken else { return }
        deviceToken = hex
        // Signed up first, so each game's server can also learn who sits in this seat (a fresh
        // sign-up registers the games itself).
        Task {
            if await !signUpForInvites() {
                for g in games where !g.isFinished { await register(g.seat) }
            }
        }
    }

    /// Asks once to see this player's Game Center friends. Game Center only lists a friend to
    /// someone who has said yes here too, so every phone asks when Play online opens, not just
    /// when someone goes to invite.
    func askForFriends() async {
        let me = GKLocalPlayer.local
        guard me.isAuthenticated,
              (try? await me.loadFriendsAuthorizationStatus()) == .notDetermined else { return }
        _ = try? await me.loadFriends()
    }

    /// Lets Game Center friends invite this phone: the server learns its player and push token,
    /// with Game Center's proof that it's really signed in as that player. Once per launch, when
    /// both are known (called on each). Once signed up, every game's server learns who sits in
    /// this phone's seat, so the others can invite it again. Returns whether it signed up.
    @discardableResult
    func signUpForInvites() async -> Bool {
        let me = GKLocalPlayer.local
        guard let deviceToken, me.isAuthenticated, invitablePlayer != me.teamPlayerID else { return false }
        let player = me.teamPlayerID
        invitablePlayer = player
        do {
            let (url, signature, salt, timestamp) = try await me.fetchItemsForIdentityVerificationSignature()
            try await BeeServer.registerPlayer(player, name: me.displayName, token: deviceToken,
                                               proof: .init(publicKeyURL: url.absoluteString, signature: signature.base64EncodedString(),
                                                            salt: salt.base64EncodedString(), timestamp: timestamp))
            signedUpPlayer = player
            for g in games where !g.isFinished { await register(g.seat) }
            return true
        } catch {
            invitablePlayer = nil
            print("Couldn't sign up for invites: \(error.localizedDescription)")
            return false
        }
    }

    private func register(_ seat: BeeServer.Seat) async {
        guard let deviceToken else { return }
        try? await BeeServer.register(seat, token: deviceToken, player: signedUpPlayer)
    }
    /// The Game Center player the server has accepted this phone's sign-up for, this launch.
    private var signedUpPlayer: String?

    /// A notification arrived while the app is open: fresh news for that game. Returns whether to
    /// show it (not when that game is already on screen).
    func notified(code: String?) -> Bool {
        guard let code, let g = games.first(where: { $0.id == code }) else { return true }
        Task { await g.refresh(); sort() }
        return open !== g
    }
}

/// Someone played with online: their Game Center player, the name they played under, and when
/// (seconds since 1970) the latest game with them began.
struct RecentPlayer: Codable, Hashable, Identifiable {
    var player: String
    var name: String
    var last: Double
    var id: String { player }

    private static let key = "onlineRecentPlayers"
    static func load() -> [RecentPlayer] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([RecentPlayer].self, from: $0) } ?? []
    }
    static func save(_ list: [RecentPlayer]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
    }
}

/// The name this phone plays online under.
@MainActor
enum OnlineName {
    static var current: String {
        get { UserDefaults.standard.string(forKey: "onlineName") ?? OwnerName.suggestion }
        set { UserDefaults.standard.set(String(newValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(20)), forKey: "onlineName") }
    }
}

/// Each online game's saved copy: this phone's seat key, and the game and its log as last seen,
/// so the list shows (and the game opens) without the network. Pass-and-play and solo keep their own.
enum OnlineSaves {
    struct Saved: Codable {
        var seat: BeeServer.Seat
        var game: BeeServer.Game
        var entries: [OnlineEntry]
    }

    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("bee-kingdom-online", isDirectory: true)
    }

    static func save(_ s: Saved) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(s).write(to: folder.appendingPathComponent("\(s.seat.code).json"), options: .atomic)
    }

    static func delete(_ code: String) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(code).json"))
    }

    static func load() -> [Saved] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            return try? JSONDecoder().decode(Saved.self, from: data)
        }
    }
}
