import Foundation
import SwiftUI
import BeeKingdomCore

/// One pass-and-play game on this phone: the engine's state plus what only the phone needs
/// (names, who's holding the phone, one step of undo, a short log). Saved after every move.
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

    struct LogLine: Codable, Hashable, Identifiable {
        var id: Int
        var seat: Int
        var text: String
    }

    init(engine: Engine, names: [String], state: GameState, viewer: Int? = nil, undoState: GameState? = nil, log: [LogLine] = []) {
        self.engine = engine
        self.names = names
        self.state = state
        self.viewer = viewer
        self.undoState = undoState
        self.log = log
    }

    static func new(cards: CardSet, players: [(name: String, hive: String)], seed: UInt64 = .random(in: 1...UInt64.max), saving: Bool = true) -> GameSession {
        let engine = Engine(cards: cards)
        let state = engine.newGame(hives: players.map(\.hive), seed: seed)
        let session = GameSession(engine: engine, names: players.map(\.name), state: state)
        session.savesToDisk = saving
        session.save()
        return session
    }

    var describer: Describer { Describer(engine: engine, state: state, names: names) }
    var cards: CardSet { engine.cards }

    /// Who the engine is waiting on (nil once the game is over).
    var decider: Int? { state.decider }
    /// The phone has to change hands before the next decision.
    var needsHandoff: Bool { decider != nil && decider != viewer }

    func takePhone() { viewer = decider; save() }

    func hive(_ seat: Int) -> Hive {
        let id = state.players[seat].hive
        return cards.hives.first { $0.id == id } ?? cards.hives[seat % cards.hives.count]
    }

    func color(_ seat: Int) -> Color { Color(hexString: hive(seat).color) }

    func legal(for seat: Int) -> [Action] { engine.legalActions(in: state, for: seat) }

    /// The state `action` would lead to, without making the move (for previews).
    func preview(_ action: Action, by seat: Int) -> GameState? { try? engine.apply(action, by: seat, to: state) }

    /// Makes a move. Returns false if the engine refused it.
    @discardableResult
    func apply(_ action: Action, by seat: Int) -> Bool {
        let before = state
        guard let after = try? engine.apply(action, by: seat, to: before) else { return false }
        state = after
        addLog(seat: seat, describer(for: before).logLine(action, by: seat, before: before, after: after))

        // Undo only takes back moves that reveal nothing new: no dice rolled, no meadow dealt,
        // and nobody else got the chance to follow.
        var undoable = false
        switch action {
        case .useDie, .press, .grow: undoable = true
        default: break
        }
        undoState = undoable && seat == before.active && after.phase == .playing && before.phase == .playing
            && after.table == before.table && after.deck == before.deck && after.turn == before.turn ? before : nil

        if after.turn != before.turn || isReroll(action) { rollTick += 1 }
        let claims = { (s: GameState) in s.players.reduce(0) { $0 + $1.claimed.count } }
        if claims(after) > claims(before) { claimTick += 1 }
        if after.result != nil && before.result == nil { winTick += 1 }
        if after.turn != before.turn, after.result == nil {
            addLog(seat: after.active, "\(names[after.active])'s turn \(roundText(after)).")
        }
        save()
        return true
    }

    func undo() {
        guard let back = undoState else { return }
        state = back
        undoState = nil
        if !log.isEmpty { log.removeLast() }
        save()
    }

    private func isReroll(_ a: Action) -> Bool { if case .reroll = a { true } else { false } }

    private func describer(for s: GameState) -> Describer { Describer(engine: engine, state: s, names: names) }

    func roundText(_ s: GameState) -> String { "(round \((s.turn - 1) / max(1, s.players.count) + 1))" }

    private func addLog(seat: Int, _ text: String) {
        log.append(LogLine(id: (log.last?.id ?? 0) + 1, seat: seat, text: text))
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
        return GameSession(engine: Engine(cards: cards), names: saved.names, state: saved.state,
                           viewer: nil, undoState: saved.undoState, log: saved.log)
    }

    static func deleteSave() { try? FileManager.default.removeItem(at: saveURL) }

    // MARK: - Quick play, for testing

    /// Plays random legal moves (no rerolls or Honey Press) until the game ends or `turns` more
    /// turns have started. Used by the debug menu and the `-autoplay` launch argument.
    func autoplay(turns: Int = .max) {
        var rng = SystemRandomNumberGenerator()
        let stopTurn = turns == .max ? Int.max : state.turn + turns
        var guardMoves = 0
        while state.decider != nil, state.turn < stopTurn, guardMoves < 20_000 {
            guardMoves += 1
            if !autoplayStep(using: &rng) { break }
        }
        viewer = nil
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
                    let line = d.steps(effect, face: face, seat: seat).joined(separator: " › ")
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
