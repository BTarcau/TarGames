import AudioToolbox
import Foundation
import SwiftUI
import BeeKingdomCore

/// One online game on this phone. Whoever holds the turn is the host: their phone applies the
/// move to the full game with `OnlineHost` (which checks it's theirs to make and legal), passes
/// for anyone who left or ran out of time, and hands the turn on. Every phone shows only its own
/// `SeatView`, so the others' missions stay hidden.
@MainActor @Observable
final class OnlineGame: Identifiable {
    let session: GameSession
    private(set) var record: MatchRecord
    private(set) var match: OnlineMatch?
    /// Something went wrong sending the last move (shown on the table, with a retry).
    private(set) var problem: String?
    private(set) var sending = false
    /// Bumped when it becomes this phone's turn while the game is open (sound and haptic).
    private(set) var yourTurnTick = 0
    private let transport: MatchTransport
    private let engine: Engine
    /// Which hive the player who starts the game asked for.
    private let startingHive: String?

    nonisolated let id: String
    var localSeat: Int { record.localSeat ?? 0 }
    var deadline: Date? { match?.deadline }
    var isSetUp: Bool { match != nil }
    var transportName: String { transport.name }
    var joinCode: String? { match?.joinCode }

    private var ticker: Task<Void, Never>?

    init(record: MatchRecord, transport: MatchTransport, cards: CardSet, startingHive: String? = nil) {
        self.record = record
        self.id = record.id
        self.transport = transport
        self.engine = Engine(cards: cards)
        self.startingHive = startingHive
        let names = record.participants.indices.map { "Player \($0 + 1)" }
        let placeholder = engine.newOnlineGame(hives: Array(cards.hives.prefix(record.participants.count).map(\.id)), seed: 1)
        session = GameSession(engine: engine, names: names, state: placeholder, viewer: record.localSeat)
        session.savesToDisk = false
        session.online = self
        load(record)
        // While the game is open: if this phone holds the game for someone whose time has run
        // out (or who left), pass for them.
        ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard let self, self.record.isLocalTurn, !self.sending, self.hostStep() else { continue }
                self.publish()
                await self.submit()
            }
        }
    }

    isolated deinit { ticker?.cancel() }

    // MARK: - Updates from the network

    /// A newer copy of the match arrived (or this phone opened it).
    func update(_ new: MatchRecord) {
        let wasMyDecision = isMyDecision
        load(new)
        if isMyDecision && !wasMyDecision { yourTurnTick += 1 }
    }

    private func load(_ r: MatchRecord) {
        record = r
        if r.data.isEmpty {
            // Nobody has set the game up yet: the player who started it does, on their turn.
            if r.isLocalTurn { setUp() }
            return
        }
        guard let m = try? OnlineMatch.decoded(from: r.data) else {
            problem = "This game was saved by a newer version of the app. Update Bee Kingdom to carry on."
            return
        }
        match = m
        if r.isLocalTurn && hostStep() { Task { await submit() } }
        publish()
    }

    private func setUp() {
        let n = record.participants.count
        var hives = engine.cards.hives.map(\.id)
        if let first = startingHive, let i = hives.firstIndex(of: first) { hives.insert(hives.remove(at: i), at: 0) }
        let names = record.participants.enumerated().map { seat, p in
            p.isLocal ? transport.playerName : (p.name ?? "Player \(seat + 1)")
        }
        match = OnlineHost.newMatch(engine: engine, hives: Array(hives.prefix(n)), names: names,
                                    seed: .random(in: 1...UInt64.max), now: .now)
        match?.joinCode = record.code.map { JoinCode.text(players: n, code: $0) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-shortLimits") {
            match?.followSeconds = 20
            match?.turnSeconds = 45
        }
        #endif
        publish()
        Task { await submit() }
    }

    // MARK: - This phone's moves

    /// The engine is waiting on this phone's player.
    var isMyDecision: Bool { match?.state.decider == localSeat && record.isLocalTurn }

    /// Makes this phone's move. Returns false if it can't be made now.
    func send(_ action: Action) -> Bool {
        guard var m = match, record.isLocalTurn else { return false }
        var host = OnlineHost(engine: engine, match: m)
        do {
            try host.receive(SeatMove(seat: localSeat, action: action, move: m.moves), from: localSeat, now: .now)
        } catch {
            problem = "That move couldn't be made: \(error)"
            return false
        }
        m = host.match
        m.names[localSeat] = transport.playerName
        match = m
        _ = hostStep()
        publish()
        Task { await submit() }
        return true
    }

    /// Passes for players who left, or whose time ran out. Returns whether anything changed.
    private func hostStep() -> Bool {
        guard let m = match else { return false }
        var host = OnlineHost(engine: engine, match: m)
        var changed = false
        for _ in 0..<200 {
            guard let d = host.match.state.decider else { break }
            let left = record.participants.indices.contains(d) && record.participants[d].status == .left
            if d == localSeat && !left { break }
            if host.passIfLate(now: left ? .distantFuture : .now) { changed = true } else { break }
        }
        if changed { match = host.match }
        return changed
    }

    /// Saves the game with Game Center and hands the turn to whoever decides next.
    func submit() async {
        guard let m = match else { return }
        sending = true
        defer { sending = false }
        do {
            let data = try m.encoded()
            if let result = m.state.result {
                try await transport.end(data, in: id, winners: result.winners)
            } else if let next = m.state.decider, next != localSeat {
                let timeout = max(60, (m.deadline ?? .now).timeIntervalSinceNow)
                try await transport.pass(data, in: id, to: next, timeout: timeout, message: message(for: next, in: m))
            } else {
                try await transport.save(data, in: id)
            }
            problem = nil
            if let fresh = try? await transport.reload(id) { record = fresh }
        } catch {
            problem = "Couldn't send your move: \(error.localizedDescription)"
        }
    }

    private func message(for seat: Int, in m: OnlineMatch) -> String {
        let name = m.names[seat]
        if m.state.phase.isFollowing { return "\(name), \(m.names[m.state.active]) finished a turn in Bee Kingdom: follow or pass." }
        if case .choosingMission = m.state.phase { return "\(name), pick your secret mission in Bee Kingdom." }
        return "\(name), it's your turn in Bee Kingdom."
    }

    private func publish() {
        guard let m = match else { return }
        var view = OnlineHost(engine: engine, match: m).view(for: localSeat)
        // This phone's own name right away, before its first move carries it to the others.
        view.names[localSeat] = transport.playerName
        session.receiveOnline(view)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-onlineAutoplay"), isMyDecision {
            let moves = m.moves
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(700))
                guard let self, self.match?.moves == moves, self.isMyDecision else { return }
                self.session.autoplayStep()
            }
        }
        #endif
    }

    func retry() {
        problem = nil
        Task { await submit() }
    }

    /// It just became this phone's turn: the "your turn" sound, and VoiceOver says so.
    func announceYourTurn() {
        AudioServicesPlaySystemSound(1057)
        if UIAccessibility.isVoiceOverRunning {
            AccessibilityNotification.Announcement(session.state.phase.isFollowing ? "Your follows" : "Your turn").post()
        }
    }

    // MARK: - Nudges and leaving

    func remind(_ seat: Int) async -> Bool {
        do { try await transport.remind(seat: seat, in: id); return true } catch { return false }
    }

    func quit() async {
        // Pass for this seat from now on: the host step does that once they've left.
        var data: Data?
        var next: Int?
        if record.isLocalTurn, var m = match {
            var host = OnlineHost(engine: engine, match: m)
            while host.match.state.decider == localSeat, host.passIfLate(now: .distantFuture) {}
            m = host.match
            data = try? m.encoded()
            next = m.state.decider
        }
        try? await transport.quit(id, data: data, nextSeat: next)
    }

    // MARK: - Who's here

    struct Presence {
        var text: String
        var symbol: String
        var isHere: Bool
    }

    /// How a seat's player is connected, for the score chips.
    func presence(_ seat: Int) -> Presence {
        guard record.participants.indices.contains(seat) else { return Presence(text: "", symbol: "circle", isHere: false) }
        let p = record.participants[seat]
        if p.isLocal { return Presence(text: "you", symbol: "person.fill", isHere: true) }
        switch p.status {
        case .waiting: return Presence(text: p.playerID == nil ? "seat open" : "invited", symbol: "envelope", isHere: false)
        case .left: return Presence(text: "left · passes", symbol: "xmark.circle", isHere: false)
        case .done: return Presence(text: "finished", symbol: "checkmark.circle", isHere: true)
        case .joined:
            if record.currentSeat == seat { return Presence(text: "has the game", symbol: "hourglass", isHere: true) }
            if let last = p.lastTurn { return Presence(text: "played \(last.formatted(.relative(presentation: .named)))", symbol: "circle.fill", isHere: true) }
            return Presence(text: "joined", symbol: "circle.fill", isHere: true)
        }
    }

    /// Seats still to join (an invite not yet accepted, or a code seat not yet taken).
    var openSeats: [Int] { record.participants.indices.filter { record.participants[$0].status == .waiting } }
}
