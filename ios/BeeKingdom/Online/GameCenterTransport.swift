@preconcurrency import GameKit
import UIKit
import BeeKingdomCore

/// Turns through Game Center's turn-based matches: Apple keeps each game between turns, sends the
/// "your turn" notifications and reminders, times turns out, and handles invites (including
/// through Messages). The phone holding the turn runs the game; see `OnlineGame`. Nothing else
/// writes the match: watches go to our own server (`WatchServer`), never as exchanges.
@MainActor
final class GameCenterTransport: NSObject, MatchTransport, GKLocalPlayerListener {
    let name = "Game Center"
    let canInvite = true
    var isSignedIn: Bool { GKLocalPlayer.local.isAuthenticated }
    private var matches: [String: GKTurnBasedMatch] = [:]
    private var continuation: AsyncStream<MatchEvent>.Continuation?
    let events: AsyncStream<MatchEvent>
    private var listening = false

    override init() {
        var c: AsyncStream<MatchEvent>.Continuation?
        events = AsyncStream { c = $0 }
        super.init()
        continuation = c
    }

    var playerName: String { GKLocalPlayer.local.isAuthenticated ? GKLocalPlayer.local.displayName : "Me" }
    var playerID: String? { GKLocalPlayer.local.isAuthenticated ? GKLocalPlayer.local.teamPlayerID : nil }

    /// Sign-in itself is `GameCenterSignIn`'s (it shows Game Center's sheet when asked). This waits
    /// a little for it, then listens for turns. If Game Center signs in later than that (a slow
    /// network, or its sheet left open), it starts listening then and says so with `.signedIn`.
    func signIn() async {
        for _ in 0..<20 where !GKLocalPlayer.local.isAuthenticated {
            try? await Task.sleep(for: .milliseconds(500))
        }
        listenIfSignedIn()
        guard !watchingSignIn else { return }
        watchingSignIn = true
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .GKPlayerAuthenticationDidChangeNotificationName) {
                guard let self else { return }
                if self.listenIfSignedIn() { self.continuation?.yield(.signedIn) }
            }
        }
    }

    private var watchingSignIn = false

    /// Registers for turn events once Game Center is signed in. Returns whether it just started.
    @discardableResult
    private func listenIfSignedIn() -> Bool {
        guard GKLocalPlayer.local.isAuthenticated, !listening else { return false }
        listening = true
        GKLocalPlayer.local.register(self)
        return true
    }

    func proof() async throws -> PlayerProof? {
        try requireSignIn()
        let (url, signature, salt, timestamp) = try await GKLocalPlayer.local.fetchItemsForIdentityVerificationSignature()
        return PlayerProof(publicKeyURL: url.absoluteString, signature: signature.base64EncodedString(),
                           salt: salt.base64EncodedString(), timestamp: timestamp)
    }

    // MARK: - Matches

    func loadMatches() async throws -> [MatchRecord] {
        try requireSignIn()
        let found = try await GKTurnBasedMatch.loadMatches()
        for m in found { matches[m.matchID] = m }
        return found.map(record)
    }

    func reload(_ id: String) async throws -> MatchRecord {
        try requireSignIn()
        let m = try await GKTurnBasedMatch.load(withID: id)
        matches[id] = m
        return record(m)
    }

    func findMatch(players: Int, code: Int?) async throws -> MatchRecord {
        try requireSignIn()
        let request = GKMatchRequest()
        request.minPlayers = players
        request.maxPlayers = players
        if let code { request.playerGroup = code }
        let m = try await GKTurnBasedMatch.find(for: request)
        matches[m.matchID] = m
        var r = record(m)
        r.code = code
        return r
    }

    /// Game Center's own screen for inviting friends (by name, or through Messages).
    /// `group` keeps one game's players apart from another's (Glass Points uses its own).
    func inviteScreen(players: Int, message: String = "Come play Bee Kingdom with me!", group: Int? = nil,
                      onMatch: @escaping (MatchRecord) -> Void, onCancel: @escaping () -> Void) -> UIViewController {
        let request = GKMatchRequest()
        request.minPlayers = players
        request.maxPlayers = players
        request.inviteMessage = message
        if let group { request.playerGroup = group }
        let vc = GKTurnBasedMatchmakerViewController(matchRequest: request)
        vc.showExistingMatches = false
        let delegate = InviteDelegate(onMatch: { [weak self] m in
            guard let self else { return }
            self.matches[m.matchID] = m
            onMatch(self.record(m))
        }, onCancel: onCancel)
        vc.turnBasedMatchmakerDelegate = delegate
        objc_setAssociatedObject(vc, &InviteDelegate.key, delegate, .OBJC_ASSOCIATION_RETAIN)
        return vc
    }

    func save(_ data: Data, in id: String) async throws {
        let m = try await matchToWrite(id)
        try await m.saveCurrentTurn(withMatch: data)
    }

    func pass(_ data: Data, in id: String, to seat: Int, timeout: TimeInterval, message: String) async throws {
        let m = try await matchToWrite(id)
        // The seat to play, then the others in seat order: if the time runs out, Game Center
        // hands the turn to the next one in the list, whose phone then passes for the late player.
        let n = m.participants.count
        let order = (0..<n).map { (seat + $0) % n }.map { m.participants[$0] }
            .filter { $0.matchOutcome == .none }
        m.message = message
        try await m.endTurn(withNextParticipants: order, turnTimeout: timeout, match: data)
    }

    func end(_ data: Data, in id: String, winners: [Int]) async throws {
        let m = try await matchToWrite(id)
        for (seat, p) in m.participants.enumerated() where p.matchOutcome == .none {
            p.matchOutcome = winners.contains(seat) ? (winners.count > 1 ? .tied : .won) : .lost
        }
        try await m.endMatchInTurn(withMatch: data)
    }

    func remind(seat: Int, in id: String) async throws {
        let m = try await match(id)
        guard m.participants.indices.contains(seat) else { return }
        try await m.sendReminder(to: [m.participants[seat]], localizableMessageKey: "REMINDER", arguments: [])
    }

    func quit(_ id: String, data: Data?, nextSeat: Int?) async throws {
        let m = try await GKTurnBasedMatch.load(withID: id)
        matches[id] = m
        if m.currentParticipant?.player == GKLocalPlayer.local, let data, let nextSeat {
            let n = m.participants.count
            let order = (0..<n).map { (nextSeat + $0) % n }.map { m.participants[$0] }
                .filter { $0.matchOutcome == .none && $0.player != GKLocalPlayer.local }
            try await m.participantQuitInTurn(with: .quit, nextParticipants: order,
                                              turnTimeout: OnlineMatch.turnLimit, match: data)
        } else {
            try await m.participantQuitOutOfTurn(with: .quit)
        }
    }

    func remove(_ id: String) async throws {
        let m = try await GKTurnBasedMatch.load(withID: id)
        try await m.remove()
        matches[id] = nil
    }

    // MARK: - Listener

    nonisolated func player(_ player: GKPlayer, receivedTurnEventFor match: GKTurnBasedMatch, didBecomeActive: Bool) {
        MainActor.assumeIsolated {
            matches[match.matchID] = match
            continuation?.yield(.updated(record(match), becameActive: didBecomeActive))
        }
    }

    nonisolated func player(_ player: GKPlayer, matchEnded match: GKTurnBasedMatch) {
        MainActor.assumeIsolated {
            matches[match.matchID] = match
            continuation?.yield(.ended(record(match)))
        }
    }

    nonisolated func player(_ player: GKPlayer, wantsToQuitMatch match: GKTurnBasedMatch) {
        // Quitting from Game Center's screens: leave without passing anyone a turn.
        Task { @MainActor in try? await match.participantQuitOutOfTurn(with: .quit) }
    }

    nonisolated func player(_ player: GKPlayer, didRequestMatchWithOtherPlayers playersToInvite: [GKPlayer]) {}

    // MARK: - Helpers

    private func requireSignIn() throws {
        guard GKLocalPlayer.local.isAuthenticated else { throw MatchTransportError.notSignedIn }
    }

    private func match(_ id: String) async throws -> GKTurnBasedMatch {
        if let m = matches[id] { return m }
        let m = try await GKTurnBasedMatch.load(withID: id)
        matches[id] = m
        return m
    }

    /// A fresh copy of the match to write to. Game Center refuses a write from a copy that is
    /// out of date, or once the turn has moved on (it timed out while the app was in the
    /// background, say), so this loads it again and checks the turn is still this phone's.
    private func matchToWrite(_ id: String) async throws -> GKTurnBasedMatch {
        let m = try await GKTurnBasedMatch.load(withID: id)
        matches[id] = m
        guard m.currentParticipant?.player?.gamePlayerID == GKLocalPlayer.local.gamePlayerID else {
            throw MatchTransportError.notYourTurn
        }
        return m
    }

    private func record(_ m: GKTurnBasedMatch) -> MatchRecord {
        let me = GKLocalPlayer.local
        let parts = m.participants.map { p -> MatchParticipant in
            let status: MatchParticipant.Status
            switch p.status {
            case .invited, .matching, .unknown: status = .waiting
            case .active: status = .joined
            case .declined: status = .left
            case .done: status = p.matchOutcome == .quit || p.matchOutcome == .timeExpired ? .left : .done
            @unknown default: status = .joined
            }
            return MatchParticipant(playerID: p.player?.gamePlayerID, name: p.player?.displayName,
                                    status: status, isLocal: p.player?.gamePlayerID == me.gamePlayerID,
                                    lastTurn: p.lastTurnDate)
        }
        let current = m.participants.firstIndex { $0 == m.currentParticipant }
        return MatchRecord(id: m.matchID, data: m.matchData ?? Data(), participants: parts,
                           currentSeat: current, isOver: m.status == .ended, code: nil)
    }
}

/// Keeps the invite screen's callbacks.
@MainActor
private final class InviteDelegate: NSObject, @preconcurrency GKTurnBasedMatchmakerViewControllerDelegate {
    nonisolated(unsafe) static var key = 0
    let onMatch: (GKTurnBasedMatch) -> Void
    let onCancel: () -> Void

    init(onMatch: @escaping (GKTurnBasedMatch) -> Void, onCancel: @escaping () -> Void) {
        self.onMatch = onMatch
        self.onCancel = onCancel
    }

    func turnBasedMatchmakerViewControllerWasCancelled(_ vc: GKTurnBasedMatchmakerViewController) {
        onCancel()
    }

    func turnBasedMatchmakerViewController(_ vc: GKTurnBasedMatchmakerViewController, didFailWithError error: Error) {
        onCancel()
    }

    func turnBasedMatchmakerViewController(_ vc: GKTurnBasedMatchmakerViewController, didFind match: GKTurnBasedMatch) {
        onMatch(match)
    }
}
