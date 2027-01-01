import Foundation
import SwiftUI
import BeeKingdomCore

/// One game on this phone, pass-and-play or solo against the Paper Nest: the engine's state plus
/// what only the phone needs (names, who's holding the phone, one step of undo, a short log, and
/// the wasps' turn being played out). Saved after every move.
@MainActor @Observable
final class GameSession: Identifiable {
    let engine: Engine
    private(set) var names: [String]
    private(set) var state: GameState
    /// The seat holding the phone right now. When the engine waits on someone else, the
    /// screen asks to hand the phone over first, so nobody sees another player's missions.
    private(set) var viewer: Int?
    /// The state before the active player's last move, while taking it back gives nothing away.
    private(set) var undoState: GameState?
    /// What happened lately, newest last.
    private(set) var log: [LogLine] = []

    // Bumped to fire haptics (and the dice wobble).
    private(set) var rollTick = 0
    private(set) var claimTick = 0
    private(set) var winTick = 0
    /// A bee stepped along a claim track (for the step sound).
    private(set) var stepTick = 0
    /// Someone gained nectar (a drip) or pollen (flowers shaken), for their sounds.
    private(set) var nectarTick = 0
    private(set) var pollenTick = 0
    /// The latest claim, for the seal stamped on the table; set with `claimTick`.
    private(set) var lastClaim: Claim?

    struct Claim: Equatable {
        var seat: Int
        var meadow: Int
    }

    /// Bumps `claimTick` (and notes the claim) if a meadow was claimed between the two states,
    /// and `stepTick` if a bee moved up a claim track.
    private func noteClaims(_ before: GameState, _ after: GameState) {
        var claimed: Claim?
        var stepped = false
        for seat in after.players.indices where before.players.indices.contains(seat) {
            if let m = after.players[seat].claimed.first(where: { !before.players[seat].claimed.contains($0) }) {
                claimed = Claim(seat: seat, meadow: m)
            }
            let steps = { (p: PlayerState) in p.bees.reduce(0) { n, b in if case .track(_, let k) = b { n + k + 1 } else { n } } }
            if steps(after.players[seat]) > steps(before.players[seat]) { stepped = true }
        }
        if let claimed {
            lastClaim = claimed
            claimTick += 1
        } else if stepped {
            stepTick += 1
        }
    }

    /// Bumps `nectarTick` or `pollenTick` if anyone has more of it than before.
    private func noteGains(_ before: GameState, _ after: GameState) {
        let seats = after.players.indices.filter { before.players.indices.contains($0) }
        if seats.contains(where: { after.players[$0].nectar > before.players[$0].nectar }) { nectarTick += 1 }
        if seats.contains(where: { after.players[$0].pollen > before.players[$0].pollen }) { pollenTick += 1 }
    }

    /// The turn whose dice this phone has thrown on screen. The engine rolls when a turn starts;
    /// the player then throws them in 3D to see what they got (not saved: reopening shows the throw again).
    var thrownTurn: Int?
    /// The bee (seat × 100 + bee) the player just watched fly to its meadow: the table puts it
    /// down there instead of sliding it over from where it was as well.
    var flownPiece: Int?
    /// The dice the last reroll on this phone rolled again, bumped with `rerollTick`.
    private(set) var lastReroll: [Int] = []
    private(set) var rerollTick = 0
    /// Dice just rerolled on this phone that haven't been thrown yet: the tray keeps them hidden
    /// so the new faces don't show before the throw. The table clears it once it throws them.
    var awaitingThrow: Set<Int> = []

    /// Solo: while the wasps' turn is being shown, the table as it stood partway through it
    /// (the real `state` is already past it). nil the rest of the time.
    private(set) var shownState: GameState?
    private var nestTask: Task<Void, Never>?
    /// Ends the wasps' turn on screen if its playback overruns, so the table can't be left stuck on it.
    private var nestWatchdog: Task<Void, Never>?
    private var nestRun = 0
    /// Set from the screen: with Reduce Motion the wasps' turn steps through without movement.
    var reduceMotion = false
    /// Off while playing at random, so no wasps' turn is shown.
    private var showsNest = true
    /// While the wasps' turn is shown, log lines from this id on are kept out of sight, so the
    /// log doesn't run ahead of the table. (They're in `log`, and saved, all along.)
    private var hideLogFrom: Int?
    private var heldLines: [String] = []

    /// The log lines to show now.
    var visibleLog: [LogLine] {
        guard showingNest, let from = hideLogFrom else { return log }
        return log.filter { $0.id < from }
    }

    struct LogLine: Codable, Hashable, Identifiable {
        var id: Int
        var seat: Int
        var text: String
        /// The game made this move for a player who ran out of time or left.
        var skipped: Bool? = nil
    }

    init(engine: Engine, names: [String], state: GameState, viewer: Int? = nil, undoState: GameState? = nil, log: [LogLine] = []) {
        self.engine = engine
        self.names = names
        self.state = state
        self.viewer = viewer
        self.undoState = undoState
        self.log = log
    }

    /// A solo game against the Paper Nest at `strength` (easiest first).
    static func newSolo(cards: CardSet, name: String, hive: String, strength: Int, seed: UInt64 = .random(in: 1...UInt64.max), saving: Bool = true) -> GameSession {
        let engine = Engine(cards: cards)
        let state = engine.newSoloGame(hive: hive, strength: strength, seed: seed)
        let session = GameSession(engine: engine, names: [name, cards.paperNest.name], state: state, viewer: 0)
        session.savesToDisk = saving
        session.save()
        return session
    }

    /// `watches`: follow with watch tokens instead of being asked after each die.
    static func new(cards: CardSet, players: [(name: String, hive: String)], watches: Bool = false,
                    seed: UInt64 = .random(in: 1...UInt64.max), saving: Bool = true) -> GameSession {
        let engine = Engine(cards: cards)
        let state = engine.newGame(hives: players.map(\.hive), seed: seed, watches: watches)
        let session = GameSession(engine: engine, names: players.map(\.name), state: state)
        session.savesToDisk = saving
        session.save()
        return session
    }

    var describer: Describer { Describer(engine: engine, state: state, names: names) }
    /// The table to draw: partway through the wasps' turn while it's being shown, else the game.
    var shown: GameState { shownState ?? state }
    var isSolo: Bool { state.solo != nil }
    func isNest(_ seat: Int) -> Bool { state.players.indices.contains(seat) && state.players[seat].isNest }
    /// The solo player's seat.
    var soloPlayer: Int { state.solo?.player ?? 0 }
    /// The wasps' turn is being shown.
    var showingNest: Bool { shownState != nil }
    var cards: CardSet { engine.cards }

    /// Who the engine is waiting on (nil once the game is over).
    var decider: Int? { state.decider }
    /// The phone has to change hands before the next decision (never online: each player has their own).
    var needsHandoff: Bool { online == nil && decider != nil && decider != viewer }
    /// Set for a moment after a move that hands the phone on, so its result can be seen first.
    var holdHandoff = false

    /// Set for an online game: moves go to the host instead of straight to the engine.
    weak var online: OnlineGame?
    var isOnline: Bool { online != nil }
    /// Several players passing one phone: the only game where a mission has to be hidden on screen.
    var sharesDevice: Bool { !isOnline && !isSolo }
    /// Online: how many moves had been made when the state last arrived.
    private var onlineMoves: Int?
    /// Online, a Fly of this phone's is put on the table at once, while the die waits on the watch
    /// server: the table as it was before it, until the game's own state comes back.
    private var aheadFrom: GameState?

    func takePhone() { viewer = decider; save() }

    func hive(_ seat: Int) -> Hive {
        let id = state.players[seat].hive
        return cards.hives.first { $0.id == id } ?? cards.hives[seat % cards.hives.count]
    }

    func color(_ seat: Int) -> Color {
        isNest(seat) ? Theme.wasp : Color(hexString: hive(seat).color)
    }

    /// The moves open to `seat`. The table asks many times each time it's drawn (the tray, each
    /// die, each meadow card), and at a full table the list runs to thousands: worked out once
    /// for the game as it stands.
    func legal(for seat: Int) -> [Action] {
        if let known = legalKnown, known.seat == seat, known.state == state { return known.actions }
        let actions = engine.legalActions(in: state, for: seat)
        legalKnown = (state, seat, actions)
        return actions
    }

    @ObservationIgnored private var legalKnown: (state: GameState, seat: Int, actions: [Action])?

    // MARK: - Watches

    /// Whether `seat`'s watch can be changed from this phone now. Passing one phone, anyone's can,
    /// at any time (watches aren't secret). Online, your own, at any time: during someone else's
    /// turn the change goes to their phone (a Game Center exchange).
    func canChangeWatch(_ seat: Int) -> Bool {
        guard state.usesWatches, !showingNest, !engine.watchActions(for: seat, in: state).isEmpty else { return false }
        guard online != nil else { return true }
        return seat == viewer
    }

    /// Watches are secret: each player sees only their own (online, this phone's seat; at one
    /// table, the player whose turn it is). One going off is seen by all, as a move.
    func showsWatches(of seat: Int) -> Bool {
        if let viewer { return viewer == seat }
        return seat == state.active
    }

    /// Sets `seat`'s watches, the whole list (empty: none).
    @discardableResult
    func setWatches(_ list: [Watch], for seat: Int) -> Bool { apply(.watches(list), by: seat) }

    /// Solo: End turn opens the watch screen first while you have Pollen for a watch that could
    /// go off on the wasps' dice, and no watches yet for all of it.
    func endsTurnWithWatches(_ seat: Int) -> Bool {
        guard state.solo != nil, state.usesWatches, state.active == seat else { return false }
        let set = state.watches(of: seat).count
        guard set < engine.maxWatches(for: seat, in: state) else { return false }
        return !engine.watchesThatCanGoOff(engine.watchOptions(for: seat, in: state), seat: seat, in: state).isEmpty
    }

    /// Why using a die this way would bring nothing, to warn before it's spent; nil when it does
    /// something. Sip Nectar / Dust Pollen with no bees to gather (or a full store), or any other
    /// move that changes nothing in any hive or on the table.
    func wastedWarning(_ action: Action, by seat: Int) -> String? {
        guard case .useDie(let i, let effect) = action, state.dice.indices.contains(i),
              let after = preview(action, by: seat, isLegal: legal(for: seat).contains(action)) else { return nil }
        let face = state.dice[i].face
        let d = describer
        let p = state.players[seat]
        if case .gather = effect {
            let r: Resource = face == .nectar ? .nectar : .pollen
            guard after.players[seat].resource(r) == p.resource(r) else { return nil }
            if p.resource(r) >= engine.maxResource(of: p) {
                return "Your \(d.resourceName(r)) is already full, so \(d.faceName(face)) won't get you any more."
            }
            // A bee gathers on its meadow's flower or its claim track.
            return r == .nectar
                ? "None of your bees are at home or at a Nectar meadow, so Sip Nectar won't get you any Nectar."
                : "None of your bees are at a Pollen meadow, so Dust Pollen won't get you any Pollen."
        }
        // Another die turned, rerolled or set aside is a change (Goldenrod Ditch, Cosmos Garden).
        let otherDice = { (g: GameState) in g.dice.indices.filter { $0 != i }.map { g.dice[$0] } }
        guard otherDice(state) == otherDice(after) else { return nil }
        // Anything else: nothing changes in any hive or on the table (the die and the counts aside).
        var before = state
        for k in before.players.indices where after.players.indices.contains(k) { before.players[k].stats = after.players[k].stats }
        guard before.players == after.players, before.table == state.table, after.table == state.table else { return nil }
        return "Using \(d.faceName(face)) this way won't change anything."
    }

    /// The follows open to `seat` that bring something besides paying for them. The engine
    /// already leaves out follows that change nothing; this also leaves out any whose only change
    /// is the Pollen paid, so a follow is never offered for nothing.
    func usefulFollows(for seat: Int) -> [Action] {
        // Asked several times each time the table is drawn, and a Fly can have over a thousand
        // ways to copy it: worked out once for the game as it stands.
        if let known = usefulFollowsKnown, known.seat == seat, known.state == state { return known.actions }
        let actions = legal(for: seat).filter { a in
            guard case .follow = a else { return false }
            guard let after = preview(a, by: seat, isLegal: true) else { return true }
            return !onlyPays(after, seat: seat)
        }
        usefulFollowsKnown = (state, seat, actions)
        return actions
    }

    @ObservationIgnored private var usefulFollowsKnown: (state: GameState, seat: Int, actions: [Action])?
    /// The last choices worked out (`choices(_:seat:steps:)`).
    @ObservationIgnored var choicesKnown: (state: GameState, seat: Int, actions: [Action], choices: [Choice])?

    /// Whether `after` differs from now only in `seat`'s Pollen (and the tallies).
    private func onlyPays(_ after: GameState, seat: Int) -> Bool {
        guard after.players.count == state.players.count, after.table == state.table, after.deck == state.deck,
              after.dice.map(\.face) == state.dice.map(\.face) else { return false }
        var mine = after.players
        for k in mine.indices {
            mine[k].stats = state.players[k].stats
            if k == seat { mine[k].pollen = state.players[k].pollen }
        }
        return mine == state.players
    }

    /// The state `action` would lead to, without making the move (for previews).
    /// A follow is shown as that follow only, before the next hive decides: in the middle of the
    /// wasps' turn the rest of their turn would give away dice not yet rolled, and at a full table
    /// working out who may follow next, for every follow, was slow.
    /// A die is shown as its own move only, before anyone follows it or a watch goes off: that
    /// is what the move brings, and working out the others' follows for every move was slow.
    /// `isLegal`: the action is one of the legal ones (from `legal(for:)`), so it isn't checked
    /// again. Checking a follow means working out every follow, which for each of a thousand
    /// follows in turn took seconds.
    func preview(_ action: Action, by seat: Int, isLegal: Bool = false) -> GameState? {
        if case .follow(let e) = action, isLegal || engine.isLegal(action, in: state, for: seat) {
            return engine.followed(e, by: seat, in: state)
        }
        return try? engine.apply(action, by: seat, to: state, knownLegal: isLegal, beforeFollows: true)
    }

    /// Makes a move. Returns false if the engine refused it.
    @discardableResult
    func apply(_ action: Action, by seat: Int) -> Bool {
        let made = make(action, by: seat)
        if made, case .reroll(let dice) = action {
            lastReroll = dice
            awaitingThrow = Set(dice)
            rerollTick += 1
        }
        if made { endTurnIfNothingLeft(after: seat) }
        return made
    }

    /// Sharing one device: once the player whose turn it is has nothing left to do (no die with a
    /// move, no reroll they can pay for, no press), the turn ends by itself and the hand-over
    /// screen for the next player comes up. After their own move there's a short pause first, so
    /// the move is seen; after someone else's follow or pass it's at once, so the device isn't
    /// handed back just to be handed on.
    private func endTurnIfNothingLeft(after seat: Int) {
        guard sharesDevice, nothingLeftToDo else { return }
        if seat != state.active { _ = make(.endTurn, by: state.active); return }
        let turn = state.turn
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, self.state.turn == turn, self.nothingLeftToDo else { return }
            _ = self.make(.endTurn, by: self.state.active)
        }
    }

    private var nothingLeftToDo: Bool {
        guard state.result == nil, state.phase == .playing else { return false }
        let moves = legal(for: state.active)
        return moves.contains(.endTurn) && !moves.contains { a in
            switch a {
            case .useDie, .reroll, .press, .grow: true
            default: false
            }
        }
    }

    /// Solo: the waiting wasp die and every other one the wasps roll this turn act without
    /// asking (no reroll offered), shown as one wasps' turn.
    func letAllWaspsGo() {
        guard online == nil, state.waitingWaspDie != nil, state.usesWatches else { return }
        _ = make(.letWaspGo, by: soloPlayer, allWasps: true)
    }

    private func make(_ action: Action, by seat: Int, allWasps: Bool = false) -> Bool {
        if let online {
            guard seat == viewer else { return false }
            let before = state, moves = onlineMoves
            guard online.send(action) else { return false }
            if onlineMoves == moves { showAhead(action, by: seat, from: before, online: online) }
            return true
        }
        let before = state
        guard var after = try? engine.apply(action, by: seat, to: before) else { return false }
        while allWasps, after.turn == before.turn, case .waspDie = after.phase,
              let next = try? engine.apply(.letWaspGo, by: seat, to: after) { after = next }
        skipNest()
        state = after
        addLog(seat: seat, allWasps ? "\(names[seat]) let all the wasp dice be."
               : describer(for: before).logLine(action, by: seat, before: before, after: after))
        let nestEvents = newNestEvents(before: before, after: after)
        let nest = after.solo?.nest ?? 0
        var nestLines = nestEvents.isEmpty ? [] : describer(for: after).nestLines(nestEvents).map { (seat: nest, text: $0) }

        // Undo only takes back moves that reveal nothing new: no dice rolled, no meadow dealt,
        // and nobody else got the chance to follow.
        var undoable = false
        switch action {
        case .useDie, .press, .grow: undoable = true
        default: break
        }
        undoState = undoable && seat == before.active && after.phase == .playing && before.phase == .playing
            && after.table == before.table && after.deck == before.deck && after.turn == before.turn ? before : nil

        if (after.turn != before.turn || isReroll(action)) && nestEvents.isEmpty { rollTick += 1 }
        noteClaims(before, after)
        noteGains(before, after)
        if after.result != nil && before.result == nil {
            winTick += 1
            if savesToDisk && showsNest { recordFinish(after, seat: ownerSeat, gameID: UUID().uuidString) }
        }
        if !nestEvents.isEmpty, before.active != nest {
            var nestTurn = before
            nestTurn.turn += 1
            nestLines.insert((seat: nest, text: "\(names[nest])'s turn \(roundText(nestTurn))."), at: 0)
        }
        if after.turn != before.turn, after.result == nil, after.active != nest || nestEvents.isEmpty {
            nestLines.append((seat: after.active, text: "\(names[after.active])'s turn \(roundText(after))."))
        }
        if !nestEvents.isEmpty && showsNest {
            hideLogFrom = (log.last?.id ?? 0) + 1
            heldLines = nestLines.map(\.text)
        }
        for line in nestLines { addLog(seat: line.seat, line.text) }
        save()
        if !nestEvents.isEmpty && showsNest {
            var start = before
            if case .follow(let e) = action { start = engine.followed(e, by: seat, in: before) }
            playNest(from: start, events: nestEvents)
        }
        return true
    }

    // MARK: - Online

    /// A new state from the host (this phone's moves come back here too). Missions of the other
    /// players aren't in it. Writes the log and fires the haptics the way a move here would.
    /// Online, before everyone has joined: the names so far.
    func showOnlineNames(_ names: [String]) { self.names = names }

    /// A bee seen flying to a meadow is shown there when it lands, not seconds later when the
    /// watch server has answered: otherwise it stays where it was and then jumps across, which
    /// looks like a second bee making the same move. Only a Fly, which rolls and deals nothing.
    private func showAhead(_ action: Action, by seat: Int, from before: GameState, online: OnlineGame) {
        switch action {
        case .useDie(_, .fly), .follow(.fly): break
        default: return
        }
        guard let after = try? engine.apply(action, by: seat, to: before), after.table == before.table, after.deck == before.deck
        else { return }
        if aheadFrom == nil { aheadFrom = before }
        state = after
        // If the move is turned down, or never comes back, the table goes back to how it was.
        let moves = onlineMoves
        Task { @MainActor [weak self, weak online] in
            for _ in 0..<120 {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, self.aheadFrom != nil, self.onlineMoves == moves else { return }
                if online?.problem != nil { break }
            }
            guard let self, let was = self.aheadFrom, self.onlineMoves == moves else { return }
            self.aheadFrom = nil
            self.state = was
        }
    }

    func receiveOnline(_ view: SeatView) {
        // An update without the move (names, watches) keeps the Fly shown ahead on the table.
        if aheadFrom != nil, view.moves == onlineMoves {
            names = view.names
            aheadFrom = view.state
            return
        }
        let before = aheadFrom ?? state
        aheadFrom = nil
        let after = view.state
        let oldMoves = onlineMoves
        names = view.names
        state = after
        onlineMoves = view.moves
        undoState = nil
        guard let oldMoves else {
            // Just opened: the log starts empty, so say which of the latest turns were skipped.
            addSkips(view.recent, in: view)
            return
        }
        guard view.moves > oldMoves else { return }
        let new = view.recent.filter { $0.move >= oldMoves }
        if new.count == 1, let m = new.first, m.skipped != nil {
            addSkips(new, in: view)
        } else if new.count == 1, let m = new.first {
            addLog(seat: m.seat, describer(for: before).logLine(m.action, by: m.seat, before: before, after: after))
        } else if !new.isEmpty {
            addLog(seat: after.active, "\(new.count) moves were made since you last looked.")
            addSkips(new, in: view)
        }
        if after.turn != before.turn && after.result == nil {
            addLog(seat: after.active, "\(names[after.active])'s turn \(roundText(after)).")
        }
        if after.turn != before.turn || after.dice.map(\.face) != before.dice.map(\.face) && after.turn == before.turn && !after.dice.isEmpty
            && new.contains(where: { isReroll($0.action) }) { rollTick += 1 }
        noteClaims(before, after)
        noteGains(before, after)
        if after.result != nil && before.result == nil { winTick += 1 }
        // Counted once per match, however often the finished game is opened again.
        if after.result != nil, let online { recordFinish(after, seat: online.localSeat, gameID: "online:" + online.id) }
    }

    // MARK: - Awards and stats

    /// Awards this phone's owner earned for the first time in this game, for the end screen.
    private(set) var newAwards: [String] = []

    /// The owner's seat in a game on this phone: you in solo, else the seat with the name the
    /// owner gave themselves (the first seat if none matches).
    var ownerSeat: Int {
        if let solo = state.solo { return solo.player }
        let me = OwnerName.saved.lowercased()
        return names.firstIndex { !me.isEmpty && $0.trimmingCharacters(in: .whitespaces).lowercased() == me } ?? 0
    }

    /// Counts a game played to the end at random (the `-demo end` launch argument), so the end
    /// screen and the Awards tab can be checked. Debug builds only.
    func recordDemoFinish() {
        #if DEBUG
        if let _ = state.result { recordFinish(state, seat: ownerSeat, gameID: UUID().uuidString) }
        #endif
    }

    private func recordFinish(_ state: GameState, seat: Int, gameID: String) {
        let new = RecordStore.shared.finished(state, seat: seat, gameID: gameID, engine: engine)
        if !new.isEmpty { newAwards = new }
    }

    // MARK: - The wasps' turn

    /// What the Paper Nest did during this move (empty if it didn't play).
    private func newNestEvents(before: GameState, after: GameState) -> [NestEvent] {
        guard let solo = after.solo else { return [] }
        let nestPlayed = before.active == solo.nest || after.players[solo.nest].stats.turns > before.players[solo.nest].stats.turns
        guard nestPlayed else { return [] }
        let from = before.active == solo.nest ? (before.solo?.log.count ?? 0) : 0
        return from < solo.log.count ? Array(solo.log[from...]) : []
    }

    /// Steps the table through the wasps' events, one at a time.
    private func playNest(from start: GameState, events: [NestEvent]) {
        var start = start
        if let nest = start.solo?.nest, start.active != nest {
            // The nest's turn starts: your dice are cleared away before its first roll.
            start.active = nest
            start.dice = []
            start.phase = .playing
        }
        shownState = start
        nestRun += 1
        let run = nestRun
        let expected = events.reduce(700) { $0 + pause(before: $1) }
        nestWatchdog?.cancel()
        nestWatchdog = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(expected + 3000))
            guard !Task.isCancelled, let self, self.nestRun == run, self.shownState != nil else { return }
            self.nestTask?.cancel()
            self.finishNest()
        }
        nestTask = Task { @MainActor [weak self] in
            for event in events {
                guard let self else { return }
                try? await Task.sleep(for: .milliseconds(self.pause(before: event)))
                if Task.isCancelled { return }
                let was = self.shownState
                withAnimation(self.reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.45 * Pace.slow, bounce: 0.2)) {
                    if var shown = self.shownState {
                        self.engine.replay(event, on: &shown)
                        self.shownState = shown
                    }
                }
                switch event {
                case .rolled, .rerolled: self.rollTick += 1
                case .claimed: if let was, let now = self.shownState { self.noteClaims(was, now) }
                case .climbed, .pushed: self.stepTick += 1
                default: break
                }
            }
            try? await Task.sleep(for: .milliseconds(700))
            if Task.isCancelled { return }
            self?.finishNest()
        }
    }

    /// Shows the log lines kept out of sight while the wasps' turn played, and reads them out
    /// with VoiceOver.
    private func flushNestLines() {
        hideLogFrom = nil
        if !heldLines.isEmpty, UIAccessibility.isVoiceOverRunning {
            AccessibilityNotification.Announcement(heldLines.joined(separator: " ")).post()
        }
        heldLines = []
    }

    private func pause(before e: NestEvent) -> Int {
        let base: Int
        switch e {
        case .rolled, .rerolled: base = 450
        case .acted, .swarmActed: base = Int(500 * Pace.slow)
        case .discarded, .swarmFizzled: base = Int(450 * Pace.slow)
        case .flew, .climbed, .pushed, .gained, .youLost: base = Int(250 * Pace.slow)
        case .claimed, .grew, .swarm, .watched: base = Int(450 * Pace.slow)
        }
        return reduceMotion ? base / 2 : base
    }

    private func finishNest() {
        nestTask = nil
        nestWatchdog?.cancel()
        nestWatchdog = nil
        flushNestLines()
        let wasShowing = shownState != nil
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { shownState = nil }
        if wasShowing, state.active != state.solo?.nest { rollTick += 1 }
    }

    /// Jumps to the end of the wasps' turn (a tap on the table).
    func skipNest() {
        nestTask?.cancel()
        nestTask = nil
        nestWatchdog?.cancel()
        nestWatchdog = nil
        shownState = nil
        flushNestLines()
    }

    func undo() {
        guard let back = undoState else { return }
        skipNest()
        state = back
        undoState = nil
        if !log.isEmpty { log.removeLast() }
        save()
    }

    private func isReroll(_ a: Action) -> Bool { if case .reroll = a { true } else { false } }

    private func describer(for s: GameState) -> Describer { Describer(engine: engine, state: s, names: names) }

    func roundText(_ s: GameState) -> String { "(round \((s.turn - 1) / max(1, s.players.count) + 1))" }

    /// A log line for each of `moves` the game made for a player who ran out of time or left.
    private func addSkips(_ moves: [SeatMove], in view: SeatView) {
        let d = describer(for: view.state)
        for m in moves {
            if let line = d.skipLine(m, recent: view.recent) { addLog(seat: m.seat, line, skipped: true) }
        }
    }

    private func addLog(seat: Int, _ text: String, skipped: Bool? = nil) {
        log.append(LogLine(id: (log.last?.id ?? 0) + 1, seat: seat, text: text, skipped: skipped))
        if log.count > 40 { log.removeFirst(log.count - 40) }
    }

    // MARK: - Saving

    private struct Saved: Codable {
        var names: [String]
        var state: GameState
        var viewer: Int?
        var undoState: GameState?
        var log: [LogLine]
    }

    static var saveURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("bee-kingdom-game.json")
    }

    /// Off for throwaway games (the power-wording check), so they don't replace the saved game.
    var savesToDisk = true

    func save() {
        guard savesToDisk else { return }
        let saved = Saved(names: names, state: state, viewer: viewer, undoState: undoState, log: log)
        do {
            try FileManager.default.createDirectory(at: Self.saveURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(saved).write(to: Self.saveURL, options: .atomic)
        } catch {
            print("Couldn't save the game: \(error)")
        }
    }

    /// The game in progress when the app was last closed, if any (and if it still decodes).
    static func restore(cards: CardSet) -> GameSession? {
        guard let data = try? Data(contentsOf: saveURL),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return nil }
        // viewer nil: whoever picks the phone up again is asked to hand it to the right player.
        // Solo has no one to hand the phone to.
        return GameSession(engine: Engine(cards: cards), names: saved.names, state: saved.state,
                           viewer: saved.state.solo?.player, undoState: saved.undoState, log: saved.log)
    }

    static func deleteSave() { try? FileManager.default.removeItem(at: saveURL) }

    // MARK: - Quick play, for testing

    /// Plays random legal moves (no rerolls or Honey Press) until the game ends or `turns` more
    /// turns have started. Used by the debug menu and the `-autoplay` launch argument.
    #if DEBUG
    /// Testing the table's crowding (`-demo crowd`): every hive's first bee at the start of the
    /// longest track on the table; second bees: two at the start of another track, one a step up
    /// it, the rest on its flower.
    func stageCrowd() {
        guard state.table.count >= 2 else { return }
        let long = state.table.max { engine.length($0) < engine.length($1) }!
        let other = state.table.first { $0 != long }!
        for seat in state.players.indices where state.players[seat].bees.count >= 2 {
            state.players[seat].bees[0] = .track(long, step: 0)
            state.players[seat].bees[1] = seat < 2 ? .track(other, step: 0) : seat == 2 ? .track(other, step: 1) : .flower(other)
        }
    }

    /// Testing bees climbing (`-demo climb`): bees on the tracks, and dice that climb them.
    /// Testing the wasp-die sheet (`-demo solo-wasps`): you have plenty to pay for rerolls, so
    /// ending your turn stops on the wasps' first die.
    func stageWaspDie() {
        state.players[soloPlayer].nectar = 9
        state.players[soloPlayer].pollen = 9
    }

    func stageClimb() {
        stageCrowd()
        let faces: [Face] = [.dance, .buzz]
        for i in state.dice.indices { state.dice[i].face = faces[i % 2]; state.dice[i].used = false }
    }

    /// Testing a card with many long choices (`-demo callhome`): Yarrow Bank on the table, the
    /// first hive's bees a step up another meadow's track and on its flower, and a Fly die to use.
    /// The active hive has claimed the meadows whose powers pick dice, faces and amounts
    /// (Goldenrod Ditch, a reroll, a trade), with Tend the Garden dice to use them.
    func stagePowers() {
        let a = state.active
        for m in [26, 27, 16, 12] where !state.players[a].claimed.contains(m) {
            state.table.removeAll { $0 == m }
            state.deck.removeAll { $0 == m }
            state.players[a].claimed.append(m)
        }
        state.players[a].pollen = 6
        state.players[a].nectar = 4
        let faces: [Face] = [.garden, .garden, .garden, .fly, .buzz, .nectar]
        for i in state.dice.indices { state.dice[i].face = faces[i % faces.count]; state.dice[i].used = false }
    }

    /// Testing a power reached by landing on a flower (`-demo goldenrod`): Goldenrod Ditch on the
    /// table, nobody's, with a bee a step up its track and two Fly dice to land on it.
    func stageGoldenrod() {
        let m = 26
        guard !state.table.isEmpty else { return }
        if !state.table.contains(m) {
            state.deck.removeAll { $0 == m }
            state.players.indices.forEach { state.players[$0].claimed.removeAll { $0 == m } }
            state.table[0] = m
        }
        let a = state.active
        state.players[a].bees[0] = .track(m, step: 1)
        let faces: [Face] = [.fly, .fly, .buzz, .pollen]
        for i in state.dice.indices { state.dice[i].face = faces[i % faces.count]; state.dice[i].used = false }
    }

    /// The active hive's Fly lands a bee on Orange Grove's flower and uses its power, so the next
    /// hive is asked whether to follow it there.
    func stageFollowFlower() {
        let grove = 12
        guard !state.table.isEmpty, !state.dice.isEmpty else { return }
        if !state.table.contains(grove) {
            state.deck.removeAll { $0 == grove }
            state.players.indices.forEach { state.players[$0].claimed.removeAll { $0 == grove } }
            state.table[0] = grove
        }
        for p in state.players.indices { state.players[p].pollen = max(state.players[p].pollen, 4) }
        state.dice[0].face = .fly
        state.dice[0].used = false
        let a = state.active
        if let fly = legal(for: a).first(where: {
            if case .useDie(0, .fly(_, .flower(grove), .some)) = $0 { true } else { false }
        }) {
            _ = apply(fly, by: a)
        }
    }

    func stageCallHome() {
        let yarrow = 40
        guard state.table.count >= 2, state.players[state.active].bees.count >= 2, !state.dice.isEmpty else { return }
        if !state.table.contains(yarrow) {
            state.deck.removeAll { $0 == yarrow }
            state.deck.append(state.table[state.table.count - 1])
            state.table[state.table.count - 1] = yarrow
        }
        let other = state.table.first { $0 != yarrow }!
        state.players[state.active].bees[0] = .track(other, step: 1)
        state.players[state.active].bees[1] = .flower(other)
        state.dice[0].face = .fly
    }
    #endif

    func autoplay(turns: Int = .max) {
        var rng = SystemRandomNumberGenerator()
        let stopTurn = turns == .max ? Int.max : state.turn + turns
        var guardMoves = 0
        showsNest = false
        skipNest()
        while state.decider != nil, state.turn < stopTurn, guardMoves < 20_000 {
            guardMoves += 1
            if !autoplayStep(using: &rng) { break }
        }
        showsNest = true
        viewer = state.solo?.player
        save()
    }

    /// One random legal move by whoever is deciding. Returns false if there was none.
    @discardableResult
    func autoplayStep() -> Bool {
        var rng = SystemRandomNumberGenerator()
        return autoplayStep(using: &rng)
    }

    private func autoplayStep(using rng: inout SystemRandomNumberGenerator) -> Bool {
        guard let seat = state.decider else { return false }
        do {
            let moves = legal(for: seat).filter {
                switch $0 {
                case .reroll, .press: false
                // Online, watches are set apart from turns (see OnlineGame's test autoplay).
                case .watches: !isOnline
                default: true
                }
            }
            let isEnder = { (a: Action) -> Bool in if case .endTurn = a { true } else if case .pass = a { true } else { false } }
            let useful = moves.filter { !isEnder($0) }
            let ender = moves.first(where: isEnder)
            guard let pick = (ender != nil && (useful.isEmpty || Int.random(in: 0..<6, using: &rng) == 0))
                    ? ender : useful.randomElement(using: &rng) else { return false }
            return apply(pick, by: seat)
        }
    }
}

#if DEBUG
extension GameSession {
    /// `-describe-powers`: plays random games and prints how the picker words each meadow
    /// power's choices, to check the wording without playing until every power turns up.
    static func printPowerWording(cards: CardSet) {
        var samples: [Int: [String]] = [:]
        for game in 0..<40 where samples.count < cards.meadows.count {
            let s = GameSession.new(cards: cards, players: [("Ann", "amber"), ("Mia", "clover"), ("Sam", "heather")], seed: UInt64(game + 1), saving: false)
            var moves = 0
            while let seat = s.state.decider, moves < 4000 {
                moves += 1
                let d = s.describer
                for a in s.legal(for: seat) {
                    var face: Face?, effect: Effect?
                    if case .useDie(let i, let e) = a { face = s.state.dice[i].face; effect = e }
                    if case .follow(let e) = a { face = s.state.followingFace; effect = e }
                    guard let face, let effect else { continue }
                    var meadow: Int?
                    if case .usePower(let m, _) = effect { meadow = m }
                    if case .fly(_, .flower(let m), let t) = effect, t != nil { meadow = m }
                    guard let meadow, (samples[meadow]?.count ?? 0) < 2 else { continue }
                    let line = d.steps(effect, face: face, seat: seat).map(Step.words).joined(separator: " › ")
                    if samples[meadow]?.contains(line) != true { samples[meadow, default: []].append(line) }
                }
                s.autoplayStep()
            }
        }
        for m in cards.meadows {
            print("\(m.num) \(m.name): \(m.power ?? "")")
            for line in samples[m.num] ?? ["(never offered)"] { print("    \(line)") }
        }
    }
}
#endif

extension Color {
    /// "#c57a0a" from cards.json.
    init(hexString: String) {
        let hex = UInt32(hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x888888
        self.init(hex: hex)
    }
}
