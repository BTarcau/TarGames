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
    /// The game moved on without this phone and was reloaded (shown on the table, no retry).
    private(set) var notice: String?
    /// Bumped when it becomes this phone's turn while the game is open (sound and haptic).
    private(set) var yourTurnTick = 0
    private let transport: MatchTransport
    private let engine: Engine
    /// Which hive the player who starts the game asked for.
    private let startingHive: String?
    /// How the player who starts the game wants following to work.
    private let startingFollowEachDie: Bool
    /// The player who starts the game picked watch tokens instead of following.
    private let startingWatches: Bool

    nonisolated let id: String
    var localSeat: Int { record.localSeat ?? 0 }
    /// The game is on this phone now, so its moves can be made here.
    var isLocalTurn: Bool { record.isLocalTurn }
    var deadline: Date? { match?.deadline }
    var isSetUp: Bool { match != nil }
    var transportName: String { transport.name }
    var joinCode: String? { match?.joinCode }

    private var ticker: Task<Void, Never>?
    /// Side moves (watch changes from the others' phones) applied here and still to be marked
    /// done with the transport. Sent with the next save.
    private var sideMovesToResolve: Set<String> = []
    /// Everyone agreed to end the game and this phone ended it: the hub takes it off the list.
    var onErased: (() -> Void)?

    init(record: MatchRecord, transport: MatchTransport, cards: CardSet, startingHive: String? = nil,
         startingFollowEachDie: Bool = true, startingWatches: Bool = false) {
        self.record = record
        self.id = record.id
        self.transport = transport
        self.engine = Engine(cards: cards)
        self.startingHive = startingHive
        self.startingFollowEachDie = startingFollowEachDie
        self.startingWatches = startingWatches
        let names = record.participants.indices.map { "Player \($0 + 1)" }
        let placeholder = engine.newOnlineGame(hives: Array(cards.hives.prefix(record.participants.count).map(\.id)), seed: 1, followEachDie: true)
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
        // While this phone holds the game its own copy is the latest: a copy from the network
        // with fewer moves (sent before this phone's last move was saved) doesn't replace it.
        if r.isLocalTurn, let current = match, m.moves < current.moves {
            // keep `current`
        } else {
            match = m
        }
        // The game is on another phone now, so whatever went wrong sending from here is over.
        if !r.isLocalTurn && !sending { problem = nil }
        if r.isLocalTurn {
            let answered = applyPendingEnd()
            let stepped = hostStep()
            let side = absorbSideMoves(r)
            if answered || stepped || side { Task { await submit() } }
        }
        publish()
    }

    // MARK: - Side moves: watch changes from a phone not holding the game

    /// Applies the watch changes the others sent while this phone holds the game. Returns
    /// whether there's anything to save (new changes, or old ones still to mark done).
    private func absorbSideMoves(_ r: MatchRecord) -> Bool {
        guard r.isLocalTurn, let m = match else { return false }
        var host = OnlineHost(engine: engine, match: m)
        var fresh = false
        for side in r.sideMoves where !sideMovesSeen.contains(side.id) {
            // Each one is tidied up with the transport once per session: the game itself keeps
            // the ids it applied, so one left behind is never applied twice.
            sideMovesSeen.insert(side.id)
            sideMovesToResolve.insert(side.id)
            fresh = true
            guard let move = try? JSONDecoder().decode(SeatMove.self, from: side.data) else { continue }
            // One that can't be applied (the game ended, say) is marked done all the same.
            _ = try? host.receiveSide(move, from: side.seat ?? move.seat, id: side.id, now: .now)
        }
        if host.match != m { match = host.match }
        return fresh
    }

    /// Side moves already picked up on this phone.
    private var sideMovesSeen: Set<String> = []

    /// From a phone not holding the game: sends a watch change to the one that is. It shows here
    /// at once and comes back in the game once that phone has applied it.
    private func sendSideMove(_ action: Action) -> Bool {
        guard var m = match, let next = try? engine.apply(action, by: localSeat, to: m.state),
              let data = try? JSONEncoder().encode(SeatMove(seat: localSeat, action: action, move: m.moves)) else { return false }
        m.state = next
        match = m
        publish()
        Task {
            do {
                try await transport.sendSideMove(data, in: id)
            } catch {
                let e = error as NSError
                problem = "Your watch change couldn't be sent: \(error.localizedDescription) (sending the watch, \(e.domain == "GKErrorDomain" ? "Game Center" : e.domain) \(e.code))"
                if let fresh = try? await transport.reload(id) { load(fresh) }
            }
        }
        return true
    }

    private func setUp() {
        let n = record.participants.count
        var hives = engine.cards.hives.map(\.id)
        if let first = startingHive, let i = hives.firstIndex(of: first) { hives.insert(hives.remove(at: i), at: 0) }
        let names = record.participants.enumerated().map { seat, p in
            p.isLocal ? transport.playerName : (p.name ?? "Player \(seat + 1)")
        }
        match = OnlineHost.newMatch(engine: engine, hives: Array(hives.prefix(n)), names: names,
                                    seed: .random(in: 1...UInt64.max), followEachDie: startingFollowEachDie,
                                    watches: startingWatches, now: .now)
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
        // A watch can change at any time: from another phone's turn it goes as a side move.
        if action.isWatch && !record.isLocalTurn { return sendSideMove(action) }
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

    /// Passes for players who left, or whose time ran out, and ends the game if the players
    /// left have all agreed to end it. Returns whether anything changed.
    private func hostStep() -> Bool {
        guard let m = match else { return false }
        var host = OnlineHost(engine: engine, match: m)
        host.checkEndVote(stillIn: stillIn)
        var changed = host.match != m
        for _ in 0..<200 {
            guard let d = host.match.state.decider else { break }
            let left = record.participants.indices.contains(d) && record.participants[d].status == .left
            if d == localSeat && !left { break }
            if host.passIfLate(now: left ? .distantFuture : .now) { changed = true } else { break }
        }
        if changed { match = host.match }
        return changed
    }

    /// Saves the game with Game Center and hands the turn to whoever decides next. One send at a
    /// time: asked again while sending, it sends once more when the first is done, with the
    /// latest game.
    func submit() async {
        if sending { submitAgain = true; return }
        sending = true
        defer { sending = false }
        repeat {
            submitAgain = false
            await sendOnce()
        } while submitAgain && problem == nil && record.isLocalTurn
    }

    /// Asked to send while a send was going: once more when it's done.
    private var submitAgain = false

    private func sendOnce() async {
        // Game Center sometimes can't be reached for a moment: try again twice before saying so.
        for attempt in 0..<3 {
            guard let m = match else { return }
            do {
                try await send(m)
                return
            } catch {
                // The game moved on without this phone (the turn timed out while the app was away,
                // or it was showing an old copy): show the game as Game Center has it now, rather
                // than retrying a move that can't be sent.
                if let fresh = try? await transport.reload(id), !fresh.isLocalTurn {
                    problem = nil
                    if let sent = fresh.data.isEmpty ? nil : try? OnlineMatch.decoded(from: fresh.data), sent.moves < m.moves {
                        notice = "The game moved on while you were away, so that move wasn't sent. This is the game as it is now."
                    }
                    load(fresh)
                    return
                }
                if attempt < 2 {
                    try? await Task.sleep(for: .seconds(2 * (attempt + 1)))
                    continue
                }
                let e = error as NSError
                problem = "Couldn't send your move: \(error.localizedDescription) (\(sendStep), \(e.domain == "GKErrorDomain" ? "Game Center" : e.domain) \(e.code))"
            }
        }
    }

    /// What the last send was doing, for the error shown when it fails.
    private var sendStep = ""

    private func send(_ m: OnlineMatch) async throws {
        let data = try m.encoded()
        // Watch changes from the others, applied here: saved and marked done first.
        // Marking them done is only tidying up: if Game Center refuses, the move still goes.
        if !sideMovesToResolve.isEmpty {
            let ids = sideMovesToResolve
            sideMovesToResolve = []
            do {
                let done = try await transport.resolveSideMoves(Array(ids), data: data, in: id)
                // Ones Game Center hasn't completed yet: tried again with the next save.
                sideMovesToResolve = ids.subtracting(done)
            } catch {
                print("Watch changes not marked done: \(error)")
            }
        }
        if m.isEndedEarly {
            // No winner: every seat counts as tied with Game Center. Then it comes off
            // everyone's list (the other phones remove it when they hear it ended).
            sendStep = "ending the game"
            try await transport.end(data, in: id, winners: Array(record.participants.indices))
            try? await transport.remove(id)
            onErased?()
            return
        } else if let result = m.state.result {
            sendStep = "ending the game"
            try await transport.end(data, in: id, winners: result.winners)
        } else if let next = m.state.decider, next != localSeat {
            let timeout = max(60, (m.deadline ?? .now).timeIntervalSinceNow)
            sendStep = "passing the turn"
            try await transport.pass(data, in: id, to: next, timeout: timeout, message: message(for: next, in: m))
        } else {
            sendStep = "saving the move"
            try await transport.save(data, in: id)
        }
        problem = nil
        notice = nil
        if let fresh = try? await transport.reload(id) {
            record = fresh
            // Watch changes that arrived while this was saving, or moves made meanwhile.
            if fresh.isLocalTurn, absorbSideMoves(fresh) || match != m {
                publish()
                submitAgain = true
            }
        }
    }

    /// Lets go of the "game moved on" notice.
    func dismissNotice() { notice = nil }

    private func message(for seat: Int, in m: OnlineMatch) -> String {
        let name = m.names[seat]
        if let vote = m.endVote, !vote.agreed.contains(seat) {
            return "\(name), \(m.names[vote.proposer]) wants to end your Bee Kingdom game. Do you agree?"
        }
        if m.state.phase.isFollowing {
            let active = m.names[m.state.active]
            return m.state.online?.afterTurn == false
                ? "\(name), \(active) used a die in Bee Kingdom: follow or pass."
                : "\(name), \(active) finished a turn in Bee Kingdom: follow or pass."
        }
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
        // Testing ending a game: after a few moves, ask to end it, and agree when asked.
        if ProcessInfo.processInfo.arguments.contains("-autoEnd"), record.isLocalTurn {
            if m.moves >= 12, canProposeEnd { Task { @MainActor [weak self] in self?.proposeEnd() } ; return }
            if endVoteWaitsOnMe { Task { @MainActor [weak self] in self?.answerEnd(agree: true) } ; return }
        }
        if ProcessInfo.processInfo.arguments.contains("-onlineAutoplay"), isMyDecision {
            let moves = m.moves
            Task { @MainActor [weak self] in
                // `-autoplayDelay ms`: slower, to act from another phone in the middle of a turn.
                let args = ProcessInfo.processInfo.arguments
                let delay = args.firstIndex(of: "-autoplayDelay").flatMap { $0 + 1 < args.count ? Int(args[$0 + 1]) : nil } ?? 700
                try? await Task.sleep(for: .milliseconds(delay))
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
        Sound.turn.play()
        if UIAccessibility.isVoiceOverRunning {
            AccessibilityNotification.Announcement(session.state.phase.isFollowing ? "Your follows" : "Your turn").post()
        }
    }

    // MARK: - Ending the game early

    /// The seats still playing: a player who left doesn't hold up a vote to end the game.
    var stillIn: [Int] {
        record.participants.indices.filter { record.participants[$0].isLocal || record.participants[$0].status == .joined }
    }

    var isEndedEarly: Bool { match?.isEndedEarly == true }
    var endVote: EndVote? { match?.endVote }
    /// Asking to end the game, or answering, made while another phone held the game: sent the
    /// next time the game comes here. True asks or agrees; false is "keep playing".
    private(set) var pendingEnd: Bool?

    /// Someone has asked to end the game and this player hasn't answered yet.
    var endVoteWaitsOnMe: Bool {
        guard let m = match, pendingEnd == nil else { return false }
        return OnlineHost(engine: engine, match: m).endVoteWaits(on: localSeat)
    }
    /// Players still to answer a proposal to end the game.
    var endVoteWaitingOn: [Int] {
        guard let vote = match?.endVote else { return [] }
        return stillIn.filter { !vote.agreed.contains($0) }
    }
    /// Nobody has asked to end the game yet (this player included).
    var canProposeEnd: Bool { match?.endVote == nil && pendingEnd == nil && !isEndedEarly && match?.state.isOver == false }

    /// Asks the others to end the game early: now if this phone holds the game, otherwise the
    /// next time it comes here (only the phone holding the game can save it).
    func proposeEnd() { decideEnd(true) }

    /// Answers a proposal to end the game early, the same way.
    func answerEnd(agree: Bool) { decideEnd(agree) }

    private func decideEnd(_ agree: Bool) {
        pendingEnd = agree
        guard record.isLocalTurn, applyPendingEnd() else { return }
        _ = hostStep()
        publish()
        Task { await submit() }
    }

    /// Puts this phone's waiting ask or answer into the game. Returns whether it changed it.
    private func applyPendingEnd() -> Bool {
        guard let agree = pendingEnd, let m = match, record.isLocalTurn else { return false }
        pendingEnd = nil
        var host = OnlineHost(engine: engine, match: m)
        if host.match.endVote == nil {
            if agree { host.proposeEnd(by: localSeat, stillIn: stillIn) }
        } else {
            host.answerEnd(by: localSeat, agree: agree, stillIn: stillIn)
        }
        match = host.match
        return host.match != m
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
