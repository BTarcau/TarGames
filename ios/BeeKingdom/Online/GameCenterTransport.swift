@preconcurrency import GameKit
import UIKit
import BeeKingdomCore

/// Online play through Game Center's turn-based matches: Apple keeps each game between turns,
/// sends the "your turn" notifications, and handles invites (including through Messages).
/// The phone holding the turn runs the game; see `OnlineGame`.
@MainActor
final class GameCenterTransport: NSObject, MatchTransport, GKLocalPlayerListener {
    let name = "Game Center"
    let canInvite = true
    private(set) var isSignedIn = false
    private var matches: [String: GKTurnBasedMatch] = [:]
    private var continuation: AsyncStream<MatchEvent>.Continuation?
    let events: AsyncStream<MatchEvent>
    /// Game Center's sign-in screen, when it asks for one.
    var signInScreen: UIViewController?
    var onSignInScreen: ((UIViewController) -> Void)?

    override init() {
        var c: AsyncStream<MatchEvent>.Continuation?
        events = AsyncStream { c = $0 }
        super.init()
        continuation = c
    }

    var playerName: String { GKLocalPlayer.local.isAuthenticated ? GKLocalPlayer.local.displayName : "Me" }

    func signIn() async {
        if GKLocalPlayer.local.isAuthenticated { isSignedIn = true; return }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            var finished = false
            GKLocalPlayer.local.authenticateHandler = { [weak self] vc, error in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let vc {
                        self.signInScreen = vc
                        self.onSignInScreen?(vc)
                        return
                    }
                    self.isSignedIn = GKLocalPlayer.local.isAuthenticated
                    if self.isSignedIn {
                        GKLocalPlayer.local.unregisterAllListeners()
                        GKLocalPlayer.local.register(self)
                    }
                    if let error { print("Game Center sign-in: \(error.localizedDescription)") }
                    if !finished { finished = true; done.resume() }
                }
            }
        }
    }

    // MARK: - Matches

    func loadMatches() async throws -> [MatchRecord] {
        try requireSignIn()
        let found = try await GKTurnBasedMatch.loadMatches()
        for m in found { matches[m.matchID] = m; answerLeftovers(m) }
        return found.map(record)
    }

    func reload(_ id: String) async throws -> MatchRecord {
        try requireSignIn()
        let m = try await GKTurnBasedMatch.load(withID: id)
        matches[id] = m
        answerLeftovers(m)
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
    func inviteScreen(players: Int, onMatch: @escaping (MatchRecord) -> Void, onCancel: @escaping () -> Void) -> UIViewController {
        let request = GKMatchRequest()
        request.minPlayers = players
        request.maxPlayers = players
        request.inviteMessage = "Come play Bee Kingdom with me!"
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

    // MARK: - Side moves (exchanges)

    func sendSideMove(_ data: Data, in id: String) async throws {
        try requireSignIn()
        let m = try await GKTurnBasedMatch.load(withID: id)
        matches[id] = m
        guard let holder = m.currentParticipant, holder.player?.gamePlayerID != GKLocalPlayer.local.gamePlayerID else {
            throw MatchTransportError.failed("The game is on this phone: make the move here.")
        }
        _ = try await m.sendExchange(to: [holder], data: data, localizableMessageKey: "WATCH_CHANGED",
                                     arguments: [], timeout: Self.sideMoveTimeout)
    }

    /// Returns the ones now done with: resolved, or no longer in the match at all. One this phone
    /// has answered that Game Center hasn't marked complete yet waits for the next save.
    func resolveSideMoves(_ ids: [String], data: Data, in id: String) async throws -> Set<String> {
        var m = try await matchToWrite(id)
        // Exchanges sent to this phone need its reply before they count as complete.
        var replied = false
        for ex in m.activeExchanges ?? [] where ids.contains(ex.exchangeID) && awaitsMyReply(ex) {
            try await answer(ex)
            replied = true
        }
        if replied { m = try await matchToWrite(id) }
        let done = (m.completedExchanges ?? []).filter { ids.contains($0.exchangeID) }
        if !done.isEmpty { try await m.saveMergedMatch(data, withResolvedExchanges: done) }
        matches[id] = m
        let waiting = Set((m.activeExchanges ?? []).map(\.exchangeID))
        return Set(ids).subtracting(waiting)
    }

    /// Side moves never expire. Game Center records a reply to an exchange that has already
    /// timed out, then rejects every later save of that match ("Invalid log state. Unrecognized
    /// reply", status 5001), which leaves the game stuck for good. Without a timeout every reply
    /// is to an exchange still open.
    static let sideMoveTimeout: TimeInterval = GKExchangeTimeoutNone

    /// Exchanges this phone has answered (or is answering), so it never answers one twice before
    /// Game Center's copy shows the reply.
    private var answered: Set<String> = []

    private func answer(_ ex: GKTurnBasedExchange) async throws {
        answered.insert(ex.exchangeID)
        do {
            try await ex.reply(withLocalizableMessageKey: "WATCH_APPLIED", arguments: [], data: Data([1]))
        } catch {
            // Not sent: it can be tried again.
            answered.remove(ex.exchangeID)
            throw error
        }
    }

    /// An exchange still open, sent to this phone, that it hasn't answered.
    private func awaitsMyReply(_ ex: GKTurnBasedExchange) -> Bool {
        let me = GKLocalPlayer.local.gamePlayerID
        return ex.status == .active && !answered.contains(ex.exchangeID)
            && ex.recipients.contains { $0.player?.gamePlayerID == me }
            && ex.replies?.contains { $0.recipient.player?.gamePlayerID == me } != true
    }

    /// Side moves sent to this phone while it held the game, still unanswered after it passed
    /// the turn on (the app closed first, say): answered now, so they complete and the phone
    /// holding the game picks them up from the completed ones. This phone can't apply them.
    private func answerLeftovers(_ m: GKTurnBasedMatch) {
        guard m.status != .ended, m.currentParticipant?.player?.gamePlayerID != GKLocalPlayer.local.gamePlayerID else { return }
        let open = (m.activeExchanges ?? []).filter(awaitsMyReply)
        guard !open.isEmpty else { return }
        for ex in open { answered.insert(ex.exchangeID) }
        Task {
            for ex in open {
                answered.remove(ex.exchangeID)
                do {
                    try await answer(ex)
                } catch {
                    print("Couldn't answer a watch change: \(error)")
                }
            }
        }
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

    nonisolated func player(_ player: GKPlayer, receivedExchangeRequest exchange: GKTurnBasedExchange, for match: GKTurnBasedMatch) {
        MainActor.assumeIsolated {
            matches[match.matchID] = match
            continuation?.yield(.sideMove(record(match)))
        }
    }

    nonisolated func player(_ player: GKPlayer, receivedExchangeCancellation exchange: GKTurnBasedExchange, for match: GKTurnBasedMatch) {}

    nonisolated func player(_ player: GKPlayer, receivedExchangeReplies replies: [GKTurnBasedExchangeReply],
                            forCompletedExchange exchange: GKTurnBasedExchange, for match: GKTurnBasedMatch) {}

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
        var r = MatchRecord(id: m.matchID, data: m.matchData ?? Data(), participants: parts,
                            currentSeat: current, isOver: m.status == .ended, code: nil)
        // Side moves for this phone to apply: exchanges sent to it, and any completed ones not yet
        // merged (sent to a phone that held the game before), oldest first.
        if let current, parts[current].isLocal {
            let toMe = (m.activeExchanges ?? []).filter { ex in
                ex.recipients.contains { $0.player?.gamePlayerID == me.gamePlayerID }
            }
            let all = (toMe + (m.completedExchanges ?? [])).sorted { ($0.sendDate ?? .distantPast) < ($1.sendDate ?? .distantPast) }
            r.sideMoves = all.compactMap { ex in
                guard let data = ex.data else { return nil }
                let seat = m.participants.firstIndex { $0.player?.gamePlayerID == ex.sender.player?.gamePlayerID }
                return SideMove(id: ex.exchangeID, seat: seat, data: data)
            }
        }
        return r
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
