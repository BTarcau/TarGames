import Foundation
import SwiftUI
import BeeKingdomCore

/// One online game on this phone.
///
/// Turns go through Game Center: whoever's decision it is holds the match. Their phone applies
/// the move to the full game with `OnlineHost`, plays for anyone who left or ran out of time, and
/// hands Game Center's turn on. Every phone shows only its own `SeatView`, so the others' missions
/// stay hidden.
///
/// Watches live on the watch server (`WatchServer`), so anyone can set theirs at any time without
/// holding the match. Before this phone uses a die it reads everyone's watches there, works out
/// which go off, and claims them (used up, and their owners told); only then is the die used. If
/// the server can't be reached within a few seconds, the die is used with no watch going off.
@MainActor @Observable
final class OnlineGame: Identifiable {
    let session: GameSession
    /// The match by game seat: as Game Center has it, except in a game that moved to a new match
    /// (see `OnlineMatch.seatPlayers`), where a seat nobody has taken yet shows as waiting.
    private(set) var record: MatchRecord
    /// The match as Game Center has it (the order players joined in), for the saved list.
    private(set) var transportRecord: MatchRecord
    /// Each game seat's place in Game Center's list (nil: not joined yet).
    private var places: [Int?] = []
    private(set) var match: OnlineMatch?
    /// Everyone's watches and the vote to end, as the watch server has them.
    private(set) var book: WatchServer.Book?
    /// This player's watches that went off and haven't been shown yet.
    private(set) var news: [WatchServer.News] = []
    /// Something went wrong sending the last move (shown on the table, with a retry).
    private(set) var problem: String?
    private(set) var sending = false
    /// Working out a die with the watch server: other moves wait.
    private(set) var checkingWatches = false
    /// A note for this player (the game moved on, the watch server couldn't be reached).
    private(set) var notice: String?
    /// Bumped when it becomes this phone's decision while the game is open (sound and haptic).
    private(set) var yourTurnTick = 0
    /// Bumped when a watch of this player's goes off while the game is open.
    private(set) var newsTick = 0
    /// The live connection to the watch server is up.
    private(set) var isLive = false
    /// Everyone agreed to end the game: the hub takes it off the list.
    var onErased: (() -> Void)?
    /// The game moved to a new match (someone made a code to let a player back in): join it with this code.
    var onMoved: ((String) -> Void)?
    /// Anything changed, for the hub's list and badge.
    var onChange: (() -> Void)?

    private let transport: MatchTransport
    private let engine: Engine
    /// Which hive the player who starts the game asked for.
    private let startingHive: String?
    /// This phone's push token, for the watch server.
    var deviceToken: String?

    nonisolated let id: String
    var localSeat: Int { record.localSeat ?? 0 }
    var isLocalTurn: Bool { record.isLocalTurn }
    var deadline: Date? { match?.deadline }
    var isSetUp: Bool { match != nil }
    var joinCode: String? { match?.joinCode }
    var isFinished: Bool { record.isOver || match?.isFinished == true || isMoved }
    /// Carries on in a new match: this one is only waiting to be left.
    var isMoved: Bool { match?.movedTo != nil }
    var isEndedEarly: Bool { match?.isEndedEarly == true }

    private var ticker: Task<Void, Never>?
    private var listener: Task<Void, Never>?
    private var socket: URLSessionWebSocketTask?

    init(record: MatchRecord, transport: MatchTransport, cards: CardSet, startingHive: String? = nil) {
        self.record = record
        self.transportRecord = record
        self.places = record.participants.indices.map { $0 }
        self.id = record.id
        self.transport = transport
        self.engine = Engine(cards: cards)
        self.startingHive = startingHive
        let names = record.participants.indices.map { "Player \($0 + 1)" }
        let n = max(2, record.participants.count)
        let placeholder = engine.newOnlineGame(hives: Array(cards.hives.prefix(n).map(\.id)), seed: 1, followEachDie: true, watches: true)
        session = GameSession(engine: engine, names: names, state: placeholder, viewer: record.localSeat)
        session.savesToDisk = false
        session.online = self
        load(record)
    }

    isolated deinit {
        ticker?.cancel()
        listener?.cancel()
        socket?.cancel()
    }

    // MARK: - Updates from Game Center

    /// A newer copy of the match arrived (or this phone opened it).
    func update(_ new: MatchRecord) {
        let wasMine = isMyDecision
        load(new)
        if isMyDecision && !wasMine { yourTurnTick += 1 }
    }

    /// Loads the match again from Game Center.
    func reload() async {
        guard !sending, !checkingWatches, let fresh = try? await transport.reload(id) else { return }
        update(fresh)
    }

    private func load(_ r: MatchRecord) {
        transportRecord = r
        arrange(r, by: match)
        if r.data.isEmpty {
            // Nobody has set the game up yet: the player who started it does, on their turn.
            if r.isLocalTurn { setUp() }
            onChange?()
            return
        }
        let decoded: OnlineMatch
        do {
            decoded = try OnlineMatch.decoded(from: r.data)
        } catch {
            problem = (error as? OnlineError) == .newerVersion
                ? "This game was saved by a newer version of the app. Update TarGames to carry on."
                : "This game can't be read."
            return
        }
        arrange(r, by: decoded)
        let r = record
        // While this phone holds the game its own copy is the latest: a copy from the network
        // with fewer moves (sent before this phone's last move was saved) doesn't replace it.
        // Only if ours carries on from it, though: a copy that went another way (another phone's
        // turn that phone later played again differently) gives way to Game Center's.
        if r.isLocalTurn, let current = match, current.continues(decoded) {
            // keep `current`
        } else {
            match = decoded
        }
        if let code = match?.movedTo {
            problem = nil
            publish()
            onChange?()
            onMoved?(code)
            return
        }
        if r.localSeat == nil, match?.seatPlayers != nil {
            problem = "You don't have a seat in this game."
        }
        // The game is on another phone now, so whatever went wrong sending from here is over.
        if !r.isLocalTurn && !sending { problem = nil }
        if r.isLocalTurn, hostStep() || needsHandOff { Task { await submit() } }
        if isEndedEarly || (r.isOver && match?.isEndedEarly == true) { onErased?() }
        publish()
        onChange?()
    }

    /// `record`: Game Center's match by game seat (see `OnlineMatch.places(of:)`).
    private func arrange(_ r: MatchRecord, by m: OnlineMatch?) {
        let p = m?.places(of: r.participants.map(\.playerID)) ?? r.participants.indices.map { $0 }
        places = p
        guard m?.seatPlayers != nil else { record = r; return }
        var out = r
        out.participants = p.map { i in
            i.map { r.participants[$0] } ?? MatchParticipant(playerID: nil, name: nil, status: .waiting, isLocal: false, lastTurn: nil)
        }
        out.currentSeat = r.currentSeat.flatMap { c in p.firstIndex { $0 == c } }
        record = out
    }

    /// Where Game Center lists `seat`'s player. A seat nobody has taken yet (in a moved game)
    /// gets Game Center's next free place, which whoever joins next fills.
    private func transportSeat(_ seat: Int) -> Int? {
        if places.indices.contains(seat), let i = places[seat] { return i }
        let parts = transportRecord.participants
        return parts.indices.first { i in parts[i].playerID == nil && !places.contains { $0 == i } }
    }

    /// In a moved game Game Center's turn can reach a phone whose player isn't deciding (they
    /// just joined, or a turn timed out): hand it on to whoever is.
    private var needsHandOff: Bool {
        guard let m = match, m.seatPlayers != nil, !m.isFinished, record.isLocalTurn,
              let d = m.state.decider else { return false }
        return d != localSeat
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
        if ProcessInfo.processInfo.arguments.contains("-shortLimits") { match?.turnSeconds = 45 }
        #endif
        publish()
        Task { await submit() }
    }

    // MARK: - This phone's moves

    /// The engine is waiting on this phone's player.
    var isMyDecision: Bool { match.map { !$0.isFinished && $0.state.decider == localSeat } == true && record.isLocalTurn }

    /// The game is waiting on this phone: its decision, an answer to "end the game?", or news.
    var waitsOnMe: Bool { !isFinished && (isMyDecision || endVoteWaitsOnMe) }

    /// Makes this phone's move. Returns false if it can't be made now.
    func send(_ action: Action) -> Bool {
        if case .watches(let list) = action { return setWatches(list) }
        guard !checkingWatches, let m = match, record.isLocalTurn, m.state.decider == localSeat else { return false }
        let move = SeatMove(seat: localSeat, action: action, move: m.moves)
        let host = OnlineHost(engine: engine, match: m)
        // Checked here first, so a move that can't be made is turned down at once.
        do {
            var copy = host
            try copy.receive(move, from: localSeat, now: .now, watches: m.state.watches)
        } catch {
            problem = "That move couldn't be made: \(error)"
            return false
        }
        // An earlier move's trouble is behind us (a failed save is tried again with this one), and
        // a Fly shown on the table ahead of the watch check takes a problem to mean this move failed.
        notice = nil
        problem = nil
        if case .useDie = action, m.state.usesWatches {
            checkingWatches = true
            Task {
                await useDie(move)
                checkingWatches = false
            }
        } else {
            commit(move, watches: book?.list ?? m.state.watches)
        }
        return true
    }

    /// A die: reads the watches, claims the ones that go off, then uses it.
    private func useDie(_ move: SeatMove) async {
        var watches: [WatchStack]? = nil
        let mid = id
        for _ in 0..<4 {
            guard let m = match, m.moves == move.move else { return }
            let host = OnlineHost(engine: engine, match: m)
            do {
                let current = try await withTimeout(seconds: 4) { try await WatchServer.book(mid) }
                if let current { book = current }
                let list = current?.list ?? Array(repeating: [], count: m.state.players.count)
                let fires = host.firesIf(move, watches: list)
                if !fires.isEmpty {
                    let claims = fires.map { f in
                        WatchServer.Fire(seat: f.seat, version: current?.watches[f.seat].version ?? 0, text: fireText(f, in: m),
                                         left: list[f.seat].removingOne(f.watch))
                    }
                    book = try await withSeat { key in
                        try await withTimeout(seconds: 4) {
                            try await WatchServer.claim(claims, id: "\(mid):\(move.move)", move: move.move, match: mid, key: key)
                        }
                    }
                }
                watches = list
                break
            } catch let p as WatchServer.Problem where p.book != nil {
                // A watch changed meanwhile: work it out again with the watches as they are now.
                book = p.book
                continue
            } catch {
                watches = nil
                break
            }
        }
        if watches == nil {
            notice = "The watch server couldn't be reached, so no watches went off for that die."
        }
        commit(move, watches: watches)
    }

    /// Applies this phone's move, plays for anyone who must be played for, and saves.
    private func commit(_ move: SeatMove, watches: [WatchStack]?) {
        guard var m = match else { return }
        var host = OnlineHost(engine: engine, match: m)
        do {
            try host.receive(move, from: localSeat, now: .now, watches: watches)
        } catch {
            problem = "That move couldn't be made: \(error)"
            return
        }
        m = host.match
        m.names[localSeat] = transport.playerName
        match = m
        _ = hostStep()
        publish()
        onChange?()
        Task { await submit() }
    }

    /// "Ann used Sip Nectar: your watch gathered Nectar (1 Pollen)." for the watch's owner.
    private func fireText(_ f: WatchFire, in m: OnlineMatch) -> String {
        let d = Describer(engine: engine, state: m.state, names: m.names)
        let cost = f.cost == 0 ? "free" : "\(f.cost) Pollen"
        return "\(m.names[m.state.active]) used \(d.faceName(f.watch.face)), so your watch went off: \(d.watchAction(f.watch, seat: f.seat)) (\(cost))."
    }

    /// Plays for players who left, or whose time ran out, and ends the game if everyone still in
    /// agreed to. Returns whether anything changed.
    private func hostStep() -> Bool {
        guard let m = match, record.isLocalTurn else { return false }
        var host = OnlineHost(engine: engine, match: m)
        if let vote = book?.vote, vote.passes(stillIn: stillIn) { host.endEarly() }
        for _ in 0..<200 {
            guard let d = host.match.state.decider, !host.match.isFinished else { break }
            let left = record.participants.indices.contains(d) && record.participants[d].status == .left
            if left {
                if !host.passFor(d, now: .now) { break }
                continue
            }
            // Late, even this phone's own player: the countdown on screen promises it.
            if !host.passIfLate(now: .now) { break }
        }
        guard host.match != m else { return false }
        match = host.match
        return true
    }

    /// Saves the game with Game Center and hands the turn to whoever decides next. One send at a
    /// time: asked again while sending, it sends once more when the first is done.
    func submit() async {
        if sending { submitAgain = true; return }
        sending = true
        defer { sending = false }
        repeat {
            submitAgain = false
            await sendOnce()
        } while submitAgain && problem == nil && record.isLocalTurn
    }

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
                // say): show the game as Game Center has it now, rather than retrying.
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
    /// The seat the last send handed the turn to, and their "your turn" words.
    private var passedTo: (seat: Int, text: String)?

    private func send(_ m: OnlineMatch) async throws {
        let data = try m.encoded()
        if m.isEndedEarly {
            // No winner: every seat counts as tied with Game Center. Then it comes off everyone's list.
            sendStep = "ending the game"
            try await transport.end(data, in: id, winners: Array(transportRecord.participants.indices))
            try? await transport.remove(id)
            onErased?()
            return
        } else if let result = m.state.result {
            sendStep = "ending the game"
            try await transport.end(data, in: id, winners: result.winners.compactMap(transportSeat))
        } else if let next = m.state.decider, next != localSeat, let place = transportSeat(next) {
            let timeout = max(60, (m.deadline ?? .now).timeIntervalSinceNow)
            sendStep = "passing the turn"
            try await transport.pass(data, in: id, to: place, timeout: timeout, message: message(for: next, in: m))
            passedTo = (next, message(for: next, in: m))
        } else {
            sendStep = "saving the move"
            try await transport.save(data, in: id)
        }
        problem = nil
        // Phones watching the game load it again at once, and the player whose turn it is now
        // hears from our server as well as from Game Center.
        let passed = passedTo
        passedTo = nil
        Task {
            guard let key = await seatKey() else { return }
            try? await WatchServer.moved(match: id, key: key, next: passed?.seat, text: passed?.text)
        }
        if let fresh = try? await transport.reload(id) {
            transportRecord = fresh
            arrange(fresh, by: match)
            if record.isLocalTurn, match != m || needsHandOff { submitAgain = true }
        }
        onChange?()
    }

    func dismissNotice() { notice = nil }

    func retry() {
        problem = nil
        Task { await submit() }
    }

    private func message(for seat: Int, in m: OnlineMatch) -> String {
        let name = m.names[seat]
        if case .choosingMission = m.state.phase { return "\(name), pick your secret mission in Bee Kingdom." }
        return "\(name), it's your turn in Bee Kingdom."
    }

    private func publish() {
        guard let m = match else {
            session.showOnlineNames(record.participants.enumerated().map { seat, p in
                p.isLocal ? transport.playerName : (p.name ?? "Player \(seat + 1)")
            })
            return
        }
        var view = OnlineHost(engine: engine, match: m).view(for: localSeat)
        // This phone's own name right away, before its first move carries it to the others; the
        // others' as they gave them to the watch server.
        view.names[localSeat] = transport.playerName
        for (seat, name) in (book?.names ?? []).enumerated() where seat != localSeat && seat < view.names.count {
            if let name, view.names[seat].hasPrefix("Player ") { view.names[seat] = name }
        }
        // Everyone's watches as they are now, from the watch server.
        if view.state.usesWatches, let list = book?.list, list.count == view.state.players.count, !m.isFinished {
            view.state.watches = list
        }
        session.receiveOnline(view)
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-autoEnd") {
            if m.moves >= 12, canProposeEnd { Task { @MainActor [weak self] in self?.proposeEnd() }; return }
            if endVoteWaitsOnMe { Task { @MainActor [weak self] in self?.answerEnd(agree: true) }; return }
        }
        if args.contains("-onlineAutoplay") {
            // A watch whenever this player has none (and right after one went off), so they keep going off.
            let mine = view.state.watches(of: localSeat)
            if !autoWatching, !news.isEmpty || (mine.isEmpty && engine.maxWatches(for: localSeat, in: view.state) > 0) {
                autoWatching = true
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(Int.random(in: 200...1500)))
                    self?.autoWatch()
                    self?.autoWatching = false
                }
            }
            if isMyDecision {
                let moves = m.moves
                Task { @MainActor [weak self] in
                    let delay = args.firstIndex(of: "-autoplayDelay").flatMap { $0 + 1 < args.count ? Int(args[$0 + 1]) : nil } ?? 700
                    try? await Task.sleep(for: .milliseconds(delay))
                    guard let self, self.match?.moves == moves, self.isMyDecision, !self.checkingWatches else { return }
                    _ = self.session.autoplayStep()
                }
            }
        }
        #endif
    }

    #if DEBUG
    private var autoWatching = false

    /// Testing: marks the news seen and sets a random watch that could go off.
    private func autoWatch() {
        let ids = news.map(\.id)
        markNewsSeen(ids)
        let s = session.state
        let options = engine.watchOptions(for: localSeat, in: s).filter { engine.watchCanGoOff($0, seat: localSeat, in: s) }
        let room = engine.maxWatches(for: localSeat, in: s) - s.watches(of: localSeat).count
        if room > 0, !options.isEmpty {
            _ = setWatches(s.watches(of: localSeat) + (0..<Int.random(in: 1...room)).map { _ in options.randomElement()! })
        }
    }
    #endif

    /// It just became this phone's turn: the "your turn" sound, and VoiceOver says so.
    func announceYourTurn() {
        Sound.turn.play()
        if UIAccessibility.isVoiceOverRunning {
            AccessibilityNotification.Announcement("Your turn").post()
        }
    }

    // MARK: - The watch server

    /// This phone's key for its seat on the watch server, taking the seat the first time.
    private func seatKey() async -> String? {
        if let key = WatchServer.key(for: id) { return key }
        guard let seat = record.localSeat, let player = transport.playerID else { return nil }
        do {
            let proof = try await transport.proof()
            let (key, book) = try await WatchServer.takeSeat(match: id, seat: seat, players: record.participants.count,
                                                             name: transport.playerName, player: player, proof: proof, token: deviceToken)
            self.book = book
            return key
        } catch {
            print("Couldn't take a seat on the watch server: \(error.localizedDescription)")
            return nil
        }
    }

    /// Runs a call that needs this phone's seat key. If the server no longer knows the key
    /// (it lost the match, or the key is from before), takes the seat again and tries once more.
    private func withSeat<T>(_ call: (String) async throws -> T) async throws -> T {
        guard let key = await seatKey() else {
            throw WatchServer.Problem(message: "This phone couldn't take its seat on the watch server.")
        }
        do {
            return try await call(key)
        } catch let p as WatchServer.Problem where p.unseated {
            WatchServer.forget(id)
            guard let fresh = await seatKey() else {
                throw WatchServer.Problem(message: "This phone couldn't take its seat on the watch server.")
            }
            return try await call(fresh)
        }
    }

    /// Sets this player's watches (the whole list; empty clears them): shown at once, saved on
    /// the watch server.
    private func setWatches(_ w: [Watch]) -> Bool {
        guard let m = match, !m.isFinished, m.state.usesWatches else { return false }
        let n = m.state.players.count
        var b = book ?? WatchServer.Book(players: n, watches: Array(repeating: .init(watch: [], version: 0), count: n),
                                         vote: nil, names: Array(repeating: nil, count: n))
        guard b.watches.indices.contains(localSeat) else { return false }
        let before = book
        let seat = localSeat
        let base = b.watches[seat].watch.list, baseVersion = before?.watches[seat].version
        b.watches[seat].watch = WatchStack(w)
        book = b
        publish()
        Task {
            do {
                do {
                    book = try await withSeat { key in try await WatchServer.setWatches(w, version: baseVersion, match: self.id, key: key) }
                } catch let p as WatchServer.Problem {
                    // A watch went off while this was being changed: make the same change to the
                    // list as it is now, so the used one doesn't come back.
                    guard let now = p.book, now.watches.indices.contains(seat) else { throw p }
                    let merged = Self.reapply(from: base, to: w, onto: now.watches[seat].watch.list,
                                              max: engine.maxWatches(for: seat, in: m.state))
                    book = try await withSeat { key in
                        try await WatchServer.setWatches(merged, version: now.watches[seat].version, match: self.id, key: key)
                    }
                }
                // Changed back meanwhile? Show the latest.
                publish()
            } catch {
                book = before
                publish()
                notice = "Your watches couldn't be saved: \(error.localizedDescription) Try again in a moment."
            }
        }
        return true
    }

    /// The change from `base` to `wanted` (watches taken off, watches added), made to `now`
    /// instead, keeping no more than `max`.
    nonisolated static func reapply(from base: [Watch], to wanted: [Watch], onto now: [Watch], max: Int) -> [Watch] {
        var removed = base, added = wanted
        for x in wanted { if let i = removed.firstIndex(of: x) { removed.remove(at: i) } }
        for x in base { if let i = added.firstIndex(of: x) { added.remove(at: i) } }
        var out = now
        for x in removed { if let i = out.firstIndex(of: x) { out.remove(at: i) } }
        out += added
        return Array(out.prefix(Swift.max(0, max)))
    }

    /// Fetches the watches, the vote and this player's news.
    func refreshWatchServer() async {
        do {
            if let b = try await WatchServer.book(id) { book = b }
            if WatchServer.key(for: id) != nil || record.localSeat != nil {
                // Ones already shown stay gone, even if the server hasn't heard yet.
                let fresh = try await withSeat { key in try await WatchServer.news(match: self.id, key: key) }.filter { !seenNews.contains($0.id) }
                if fresh.map(\.id) != news.map(\.id) {
                    if fresh.count > news.count { newsTick += 1 }
                    news = fresh
                }
            }
        } catch {
            return
        }
        if record.isLocalTurn, hostStep() || needsHandOff { Task { await submit() } }
        publish()
        onChange?()
    }

    /// News shown on this phone.
    private var seenNews: Set<String> = []

    /// The news was shown: the server forgets it.
    func markNewsSeen(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        seenNews.formUnion(ids)
        news.removeAll { ids.contains($0.id) }
        guard let key = WatchServer.key(for: id) else { return }
        Task { try? await WatchServer.seen(ids, match: id, key: key) }
        onChange?()
    }

    /// This player can afford another watch: they have the Pollen a watch costs when it goes off.
    var canAffordWatch: Bool {
        let s = session.state
        guard s.players.indices.contains(localSeat) else { return false }
        return s.players[localSeat].pollen >= engine.rules.followCost && !engine.watchActions(for: localSeat, in: s).isEmpty
    }

    /// The device token arrived: the watch server learns where to send this seat's news.
    func register(token: String) async {
        deviceToken = token
        guard let key = WatchServer.key(for: id) else { return }
        try? await WatchServer.device(token, match: id, key: key)
    }

    // MARK: - Live updates while the game is open

    /// Listens to the watch server while the game is on screen: a WebSocket that says when the
    /// watches, the news or the match changed, and a slower check now and then.
    func startWatching() {
        guard listener == nil else { return }
        listener = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                await self?.listen()
                try? await Task.sleep(for: .seconds(3))
            }
        }
        ticker = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refreshWatchServer()
                // Time running out, while this phone holds the game.
                if self.record.isLocalTurn, !self.sending, !self.checkingWatches, self.hostStep() {
                    self.publish()
                    await self.submit()
                }
                if !self.isLive { await self.reload() }
                try? await Task.sleep(for: .seconds(self.isLive ? 20 : 5))
            }
        }
    }

    func stopWatching() {
        listener?.cancel()
        ticker?.cancel()
        listener = nil
        ticker = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        isLive = false
    }

    private func listen() async {
        let ws = WatchServer.live(id)
        socket?.cancel()
        socket = ws
        ws.resume()
        defer { isLive = false; ws.cancel() }
        while !Task.isCancelled {
            do {
                let message = try await ws.receive()
                isLive = true
                guard case .string(let text) = message,
                      let change = try? JSONDecoder().decode(WatchServer.Change.self, from: Data(text.utf8)) else { continue }
                if let b = change.book { book = b }
                switch change.changed {
                case "match": await reload()
                case "news": await refreshWatchServer()
                default:
                    if record.isLocalTurn, hostStep() { Task { await submit() } }
                    publish()
                    onChange?()
                }
            } catch {
                return
            }
        }
    }

    // MARK: - Ending the game early

    /// The seats still playing: a player who left doesn't hold up a vote to end the game.
    var stillIn: [Int] {
        record.participants.indices.filter { record.participants[$0].isLocal || record.participants[$0].status == .joined }
    }

    var endVote: EndVote? { isFinished ? nil : book?.vote }

    /// Someone has asked to end the game and this player hasn't answered yet.
    var endVoteWaitsOnMe: Bool { endVote.map { !$0.agreed.contains(localSeat) } ?? false }
    /// Players still to answer a proposal to end the game.
    var endVoteWaitingOn: [Int] {
        guard let vote = endVote else { return [] }
        return stillIn.filter { !vote.agreed.contains($0) }
    }
    /// Nobody has asked to end the game yet.
    var canProposeEnd: Bool { isSetUp && endVote == nil && !isFinished }

    func proposeEnd() { vote(true) }
    func answerEnd(agree: Bool) { vote(agree) }

    private func vote(_ agree: Bool) {
        Task {
            do {
                book = try await withSeat { key in try await WatchServer.vote(agree, match: self.id, key: key) }
                if record.isLocalTurn, hostStep() { await submit() }
                publish()
                onChange?()
            } catch {
                notice = "That couldn't be sent: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Nudges and leaving

    func remind(_ seat: Int) async -> Bool {
        guard places.indices.contains(seat), let place = places[seat] else { return false }
        do { try await transport.remind(seat: place, in: id); return true } catch { return false }
    }

    /// Leaves the game for good: from now on it's played for this seat.
    func quit() async {
        var data: Data?
        var next: Int?
        if record.isLocalTurn, var m = match {
            var host = OnlineHost(engine: engine, match: m)
            while host.passFor(localSeat, now: .now) {}
            m = host.match
            data = try? m.encoded()
            next = m.state.decider.flatMap(transportSeat)
        }
        try? await transport.quit(id, data: data, nextSeat: next)
    }

    // MARK: - Letting a player who left back in

    /// Seats whose player left the game (it plays for them).
    var leftSeats: [Int] { record.participants.indices.filter { record.participants[$0].status == .left } }

    /// Someone left and this phone holds the game, so it can move the game to a new match they
    /// can join with a code. (Game Center never lets a player who quit back into the same match.)
    var canBringBack: Bool {
        isSetUp && !isFinished && record.isLocalTurn && !sending && !checkingWatches && !leftSeats.isEmpty
    }

    /// The game as it is now, to carry on in a new match joined with `code`: the players still in
    /// keep their seats, and whoever joins with the code takes the seats of those who left.
    func copyForReturn(code: String) -> OnlineMatch? {
        guard canBringBack, var m = match else { return nil }
        m.seatPlayers = record.participants.map(\.playerID)
        m.reopened = record.participants.indices.filter { !record.participants[$0].isLocal && record.participants[$0].status != .joined }
        m.joinCode = code
        m.movedTo = nil
        m.since = .now
        return m
    }

    /// Leaves this match for good because the game moved to the one joined with `code`: the
    /// others' phones see where it went and follow. The last one out ends it.
    func leave(movedTo code: String) async {
        var data: Data?
        if var m = match {
            m.movedTo = code
            match = m
            data = try? m.encoded()
        }
        let others = record.participants.indices.filter { $0 != localSeat && record.participants[$0].status == .joined }
        if record.isLocalTurn, let data {
            if let next = others.first {
                try? await transport.quit(id, data: data, nextSeat: transportSeat(next))
            } else {
                try? await transport.end(data, in: id, winners: Array(transportRecord.participants.indices))
            }
        } else {
            try? await transport.quit(id, data: nil, nextSeat: nil)
        }
        if let key = WatchServer.key(for: id) { try? await WatchServer.moved(match: id, key: key, next: nil, text: nil) }
        onChange?()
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
        case .waiting:
            if match?.reopened?.contains(seat) == true { return Presence(text: "can rejoin with the code", symbol: "arrow.uturn.backward.circle", isHere: false) }
            return Presence(text: p.playerID == nil ? "seat open" : "invited", symbol: "envelope", isHere: false)
        case .left: return Presence(text: "left · played for them", symbol: "xmark.circle", isHere: false)
        case .done: return Presence(text: "finished", symbol: "checkmark.circle", isHere: true)
        case .joined:
            if record.currentSeat == seat { return Presence(text: "has the game", symbol: "hourglass", isHere: true) }
            if let last = p.lastTurn { return Presence(text: "played \(last.formatted(.relative(presentation: .named)))", symbol: "circle.fill", isHere: true) }
            return Presence(text: "joined", symbol: "circle.fill", isHere: true)
        }
    }

    /// Seats still to join (an invite not yet accepted, or a code seat not yet taken).
    var openSeats: [Int] { record.participants.indices.filter { record.participants[$0].status == .waiting } }

    // MARK: - For the list

    /// One line about the game, for the list.
    var summary: (title: String, detail: String) {
        let names = session.names
        let others = names.enumerated().filter { $0.offset != localSeat }.map(\.element)
        let title = "With " + ListFormatter.localizedString(byJoining: others)
        if isEndedEarly { return (title, "Ended early · everyone agreed") }
        if let code = match?.movedTo { return (title, "Moved to a new game · join code \(code)") }
        if let result = match?.state.result {
            return (title, "Finished · won by " + ListFormatter.localizedString(byJoining: result.winners.map { names.indices.contains($0) ? names[$0] : "?" }))
        }
        if record.isOver { return (title, "Finished") }
        if !news.isEmpty { return (title, news.count == 1 ? "Your watch went off" : "Your watches went off \(news.count) times") }
        if let vote = endVote, endVoteWaitsOnMe { return (title, "\(names.indices.contains(vote.proposer) ? names[vote.proposer] : "Someone") wants to end it") }
        if isMyDecision { return (title, "Your move") }
        if let seat = record.currentSeat { return (title, "Waiting for \(names.indices.contains(seat) ? names[seat] : "a player")") }
        return (title, "Waiting for players")
    }

    /// Games waiting on this phone first, then the others; finished ones last.
    var rank: Int { isFinished ? 2 : (waitsOnMe || !news.isEmpty) ? 0 : 1 }
}

/// Runs `work`, giving up after `seconds`.
private func withTimeout<T: Sendable>(seconds: Double, _ work: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await work() }
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw URLError(.timedOut)
        }
        let first = try await group.next()!
        group.cancelAll()
        return first
    }
}
