import Foundation
import SwiftUI
import BeeKingdomCore

/// One online game on this phone. The server keeps the game's log; this phone replays it into an
/// `OnlineTable`, the same way every other phone does, and shows its own seat's view of it.
///
/// A move made here shows at once: it waits in `pending` (applied on top of the log) until the
/// server has it in the log. If the game moved on first (someone's time ran out, say) the log
/// skips it, the same way on every phone, and this phone says so.
@MainActor @Observable
final class OnlineGame: Identifiable {
    let session: GameSession
    nonisolated let id: String
    let seat: BeeServer.Seat
    private(set) var game: BeeServer.Game
    /// The game as the log has it (nil until everyone has joined).
    private(set) var table: OnlineTable?
    /// The game as shown: the log plus this phone's moves still on their way.
    private(set) var shown: OnlineTable?
    /// The log so far, for the saved copy.
    private(set) var entries: [OnlineEntry] = []
    /// Something went wrong sending (shown on the table, with a retry).
    private(set) var problem: String?
    /// A move of this phone's didn't count (shown on the table, no retry).
    private(set) var notice: String?
    private(set) var sending = false
    /// Bumped when it becomes this phone's decision while the game is open (sound and haptic).
    private(set) var yourTurnTick = 0
    /// The live connection is up, so changes arrive at once.
    private(set) var isLive = false
    /// Called after anything changes, so the hub can save it and sort its list.
    var onChange: (() -> Void)?
    /// Everyone agreed to end the game: the hub takes it off the list.
    var onErased: (() -> Void)?

    private let engine: Engine
    private struct Pending { var id: String; var post: OnlinePost }
    private var pending: [Pending] = []
    /// A pass for lateness already sent: for which decision (counted by `decisions`), and when.
    private var timeoutSent: (at: Int, when: Date)?
    private var socket: URLSessionWebSocketTask?
    private var poller: Task<Void, Never>?
    private var listener: Task<Void, Never>?

    var localSeat: Int { seat.seat }
    var isSetUp: Bool { table != nil }
    var joinCode: String? { game.code }
    var deadline: Date? { shown?.deadline }
    var isFinished: Bool { shown?.isFinished == true }
    var isEndedEarly: Bool { shown?.endedEarly == true }
    var names: [String] { (0..<game.players).map { $0 < game.seats.count ? game.seats[$0].name : "Open seat" } }
    /// Seats still to fill.
    var openSeats: [Int] { Array(game.seats.count..<max(game.seats.count, game.players)) }

    /// The game is waiting on this phone: its decision, or an answer to "end the game?".
    var waitsOnMe: Bool {
        guard let t = shown, !t.isFinished else { return false }
        return t.state.decider == localSeat || t.endVoteWaits(on: localSeat)
    }
    var isMyDecision: Bool { shown.map { !$0.isFinished && $0.state.decider == localSeat } ?? false }

    init(seat: BeeServer.Seat, game: BeeServer.Game, entries: [OnlineEntry], cards: CardSet) {
        self.seat = seat
        self.id = seat.code
        self.game = game
        self.engine = Engine(cards: cards)
        let placeholder = engine.newOnlineGame(hives: Array(cards.hives.prefix(game.players).map(\.id)), seed: 1, followEachDie: true)
        session = GameSession(engine: engine, names: (0..<game.players).map { "Player \($0 + 1)" }, state: placeholder, viewer: seat.seat)
        session.savesToDisk = false
        session.online = self
        absorb(game, entries)
    }

    isolated deinit { poller?.cancel(); listener?.cancel(); socket?.cancel() }

    // MARK: - The log

    /// Takes in the game and new entries from the server (or the saved copy).
    private func absorb(_ g: BeeServer.Game, _ new: [OnlineEntry]) {
        let wasMine = isMyDecision
        game = g
        if table == nil, let setup = g.setup { table = OnlineTable(engine: engine, setup: setup) }
        var mineSkipped = false
        for e in new where e.seq == entries.count + 1 {
            entries.append(e)
            let counted = table?.apply(e) ?? false
            if let i = pending.firstIndex(where: { $0.id == e.id }) {
                pending.remove(at: i)
                if !counted, case .action(let a, _) = e.post, !a.isWatch { mineSkipped = true }
            }
        }
        if mineSkipped {
            notice = "The game moved on before your move got there, so it didn't count. This is the game as it is now."
            // Anything after it was made on the same old state.
            pending.removeAll { if case .action(let a, _) = $0.post { !a.isWatch } else { false } }
        }
        rebuildShown()
        if isMyDecision && !wasMine { yourTurnTick += 1 }
        publish()
        if shown?.endedEarly == true { onErased?() }
        onChange?()
    }

    /// The log plus this phone's moves on their way.
    private func rebuildShown() {
        guard var t = table else { shown = nil; return }
        for p in pending {
            t.apply(OnlineEntry(seq: t.seq + 1, seat: localSeat, time: .now, id: p.id, post: p.post))
        }
        shown = t
    }

    /// Fetches what's new from the server.
    func refresh() async {
        do {
            let (g, new) = try await BeeServer.fetch(id, since: entries.count)
            if g.count < entries.count {
                // The server's log is shorter than ours (it can't be, but just in case): start over.
                entries = []
                table = nil
                let (g2, all) = try await BeeServer.fetch(id, since: 0)
                absorb(g2, all)
            } else {
                absorb(g, new)
            }
            if !sending, problem != nil, pending.isEmpty { problem = nil }
        } catch {
            if !isLive { problem = Self.describe(error, doing: "loading the game") }
        }
        await passIfLate()
    }

    // MARK: - This phone's moves

    /// Makes this phone's move. Returns false if it can't be made now.
    func send(_ action: Action) -> Bool {
        guard let t = shown, !t.isFinished else { return false }
        let at = t.decisions
        if !action.isWatch {
            guard t.state.decider == localSeat, (try? engine.apply(action, by: localSeat, to: t.state)) != nil else { return false }
        }
        enqueue(.action(action, at: at))
        return true
    }

    private func enqueue(_ post: OnlinePost) {
        notice = nil
        pending.append(Pending(id: UUID().uuidString, post: post))
        let before = shown
        rebuildShown()
        publish()
        notifications[pending.last!.id] = notify(before: before, after: shown, post: post)
        Task { await flush() }
    }

    /// Who to tell about each pending post, worked out when it was made.
    private var notifications: [String: BeeServer.Notify] = [:]

    /// Sends the waiting moves, oldest first, one at a time.
    func flush() async {
        if sending { return }
        sending = true
        defer { sending = false }
        while let next = pending.first {
            var sent = false
            for attempt in 0..<3 {
                do {
                    _ = try await BeeServer.post(seat, id: next.id, post: next.post, notify: notifications[next.id])
                    sent = true
                    break
                } catch {
                    if let p = error as? BeeServer.Problem {
                        // The server turned it down (the game is gone, say): drop it.
                        problem = p.message
                        pending.removeAll { $0.id == next.id }
                        rebuildShown()
                        publish()
                        break
                    }
                    if attempt < 2 { try? await Task.sleep(for: .seconds(2 * (attempt + 1))); continue }
                    problem = Self.describe(error, doing: "sending your move")
                    return
                }
            }
            notifications[next.id] = nil
            if sent { problem = nil }
            // Picks up the entry (and anything the others posted before it).
            await refresh()
            // Still waiting: the refresh failed. Try again later rather than sending it twice now.
            if pending.first?.id == next.id { return }
        }
    }

    func retry() {
        problem = nil
        Task { await flush(); await refresh() }
    }

    func dismissNotice() { notice = nil }

    /// If the decider's time has run out, posts the pass for them (any phone may). A little after
    /// the deadline, so the server's clock agrees.
    private func passIfLate() async {
        guard let t = table, pending.isEmpty, t.isLate(now: Date.now.addingTimeInterval(-5)) else { return }
        // Sent already: once more a minute later, in case this phone's clock ran ahead of the server's.
        if let sent = timeoutSent, sent.at == t.decisions, Date.now.timeIntervalSince(sent.when) < 60 { return }
        timeoutSent = (t.decisions, .now)
        enqueue(.timeout(at: t.decisions))
    }

    /// Who's waiting after a post: the new decider (if it's someone else), or everyone, for a
    /// request to end the game.
    private func notify(before: OnlineTable?, after: OnlineTable?, post: OnlinePost) -> BeeServer.Notify? {
        guard let after else { return nil }
        let names = after.names
        let me = names[localSeat]
        if case .endVote(true) = post, before?.endVote == nil, after.endVote != nil {
            let others = after.stillIn.filter { $0 != localSeat }
            return BeeServer.Notify(seats: others, text: "\(me) wants to end your Bee Kingdom game. Do you agree?")
        }
        if after.endedEarly {
            return BeeServer.Notify(seats: after.stillIn.filter { $0 != localSeat }, text: "Everyone agreed: your Bee Kingdom game with \(me) has ended.")
        }
        if let result = after.state.result, before?.state.result == nil {
            let winners = ListFormatter.localizedString(byJoining: result.winners.map { names[$0] })
            return BeeServer.Notify(seats: after.stillIn.filter { $0 != localSeat }, text: "Your Bee Kingdom game is over: \(winners) won.")
        }
        guard let next = after.state.decider, next != localSeat, !after.left.contains(next),
              next != before?.state.decider || after.since != before?.since else { return nil }
        return BeeServer.Notify(seats: [next], text: message(for: next, in: after))
    }

    private func message(for seat: Int, in t: OnlineTable) -> String {
        let name = t.names[seat]
        if t.state.phase.isFollowing {
            let active = t.names[t.state.active]
            return t.state.online?.afterTurn == false
                ? "\(name), \(active) used a die in Bee Kingdom: follow or pass."
                : "\(name), \(active) finished a turn in Bee Kingdom: follow or pass."
        }
        if case .choosingMission = t.state.phase { return "\(name), pick your secret mission in Bee Kingdom." }
        return "\(name), it's your turn in Bee Kingdom."
    }

    private func publish() {
        guard let t = shown else {
            session.showOnlineNames(names)
            return
        }
        session.receiveOnline(t.view(for: localSeat))
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        // Testing ending a game: after a few moves, ask to end it, and agree when asked.
        if args.contains("-autoEnd"), pending.isEmpty {
            if t.decisions >= 12, canProposeEnd { Task { @MainActor [weak self] in self?.proposeEnd() }; return }
            if endVoteWaitsOnMe { Task { @MainActor [weak self] in self?.answerEnd(agree: true) }; return }
        }
        if args.contains("-onlineAutoplay"), isMyDecision, pending.isEmpty {
            let decisions = t.decisions
            Task { @MainActor [weak self] in
                // `-autoplayDelay ms`: slower, to act from another phone in the middle of a turn.
                let delay = args.firstIndex(of: "-autoplayDelay").flatMap { $0 + 1 < args.count ? Int(args[$0 + 1]) : nil } ?? 700
                try? await Task.sleep(for: .milliseconds(delay))
                guard let self, self.shown?.decisions == decisions, self.isMyDecision, self.pending.isEmpty else { return }
                _ = self.session.autoplayStep()
            }
        }
        #endif
    }

    /// It just became this phone's decision: the "your turn" sound, and VoiceOver says so.
    func announceYourTurn() {
        Sound.turn.play()
        if UIAccessibility.isVoiceOverRunning {
            AccessibilityNotification.Announcement(session.state.phase.isFollowing ? "Your follows" : "Your turn").post()
        }
    }

    // MARK: - Live updates while the game is open

    /// Listens for changes while the game is on screen: a WebSocket that says when the log grew,
    /// and a slower check now and then (also when the socket is down, and for time running out).
    func startWatching() {
        guard poller == nil else { return }
        listener = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await self?.listen()
                try? await Task.sleep(for: .seconds(3))
            }
        }
        poller = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                let live = self?.isLive ?? false
                try? await Task.sleep(for: .seconds(live ? 20 : 4))
            }
        }
    }

    func stopWatching() {
        poller?.cancel()
        listener?.cancel()
        poller = nil
        listener = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        isLive = false
    }

    private func listen() async {
        let ws = BeeServer.live(id)
        socket?.cancel()
        socket = ws
        ws.resume()
        defer { isLive = false; ws.cancel() }
        while !Task.isCancelled {
            do {
                _ = try await ws.receive()
                isLive = true
                await refresh()
            } catch {
                return
            }
        }
    }

    // MARK: - Ending the game early

    var endVote: EndVote? { shown?.endVote }
    var endVoteWaitsOnMe: Bool { shown?.endVoteWaits(on: localSeat) == true }
    /// Players still to answer a proposal to end the game.
    var endVoteWaitingOn: [Int] {
        guard let t = shown, let vote = t.endVote else { return [] }
        return t.stillIn.filter { !vote.agreed.contains($0) }
    }
    /// Nobody has asked to end the game yet.
    var canProposeEnd: Bool { shown.map { $0.endVote == nil && !$0.isFinished } ?? false }

    func proposeEnd() { enqueue(.endVote(agree: true)) }
    func answerEnd(agree: Bool) { enqueue(.endVote(agree: agree)) }

    // MARK: - Nudges and leaving

    func remind(_ seat: Int) async -> Bool {
        do { try await BeeServer.remind(self.seat, to: seat); return true } catch { return false }
    }

    /// Leaves the game for good: from now on it's played for this seat.
    func quit() async {
        guard isSetUp, !isFinished else { return }
        pending.append(Pending(id: UUID().uuidString, post: .leave))
        await flush()
    }

    // MARK: - Who's here

    struct Presence {
        var text: String
        var symbol: String
        var isHere: Bool
    }

    /// How a seat's player is doing, for the score chips.
    func presence(_ seat: Int) -> Presence {
        if seat == localSeat { return Presence(text: "you", symbol: "person.fill", isHere: true) }
        if seat >= game.seats.count { return Presence(text: "seat open", symbol: "envelope", isHere: false) }
        guard let t = shown else { return Presence(text: "joined", symbol: "circle.fill", isHere: true) }
        if t.left.contains(seat) { return Presence(text: "left · played for them", symbol: "xmark.circle", isHere: false) }
        if t.isFinished { return Presence(text: "finished", symbol: "checkmark.circle", isHere: true) }
        if t.state.decider == seat { return Presence(text: "to play", symbol: "hourglass", isHere: true) }
        if let last = t.lastSeen[seat] { return Presence(text: "played \(last.formatted(.relative(presentation: .named)))", symbol: "circle.fill", isHere: true) }
        return Presence(text: "joined", symbol: "circle.fill", isHere: true)
    }

    // MARK: - For the list

    /// One line about the game, for the list.
    var summary: (title: String, detail: String) {
        let others = names.enumerated().filter { $0.offset != localSeat && $0.offset < game.seats.count }.map(\.element)
        let title = others.isEmpty ? "Game \(id)" : "With " + ListFormatter.localizedString(byJoining: others)
        guard let t = shown else {
            let open = game.openSeats
            return (title, open == 1 ? "Waiting for 1 more player · code \(id)" : "Waiting for \(open) more players · code \(id)")
        }
        if t.endedEarly { return (title, "Ended early · everyone agreed") }
        if let result = t.state.result {
            return (title, "Finished · won by " + ListFormatter.localizedString(byJoining: result.winners.map { t.names[$0] }))
        }
        if t.left.contains(localSeat) { return (title, "You left this game") }
        if let vote = t.endVote, t.endVoteWaits(on: localSeat) { return (title, "\(t.names[vote.proposer]) wants to end it") }
        if t.state.decider == localSeat { return (title, t.state.phase.isFollowing ? "Your follows" : "Your move") }
        if let d = t.state.decider { return (title, "Waiting for \(t.names[d])") }
        return (title, "")
    }

    /// Games waiting on this phone first, then the others; finished ones last.
    var rank: Int { isFinished ? 2 : waitsOnMe ? 0 : 1 }

    private static func describe(_ error: Error, doing: String) -> String {
        if let p = error as? BeeServer.Problem { return p.message }
        if (error as? URLError)?.code == .notConnectedToInternet { return "No internet connection: \(doing) will try again." }
        return "Couldn't reach the game server (\(doing)). \(error.localizedDescription)"
    }
}
