import SwiftUI
import UIKit
import simd

/// Orbs' game on screen: the game, the cursor, how the cube is turned, and the hold that places an orb.
@MainActor @Observable
final class OrbsModel {
    /// How long a finger must rest on the right pad to place an orb.
    static let holdSeconds = 2.0
    private static let saveKey = "orbs-game"
    private static let modeKey = "orbs-computer"

    private(set) var game: OrbsGame?
    private(set) var cursor = OrbsLines.index(1, 2, 2)
    /// How the cube is turned on screen.
    private(set) var spin: simd_quatf
    /// How close the cube looks: 1 shows all of it.
    private(set) var zoom = 1.0
    private static let startSpin = simd_quatf(angle: -0.35, axis: [1, 0, 0]) * simd_quatf(angle: 0.5, axis: [0, 1, 0])
    static let zoomRange = 0.7...2.5
    /// The computer is choosing its space.
    private(set) var thinking = false
    /// A finger is resting on the right pad and the orb is on its way.
    private(set) var charging = false
    /// Points just scored, to flash by the score: (player, how many).
    private(set) var flash: (player: Int, points: Int)?
    /// The New game choice: play the computer, or two players on one phone.
    var computer: Bool { didSet { TGStore.set(Self.modeKey, computer) } }

    @ObservationIgnored let scene = OrbsScene()
    @ObservationIgnored private var hold: Task<Void, Never>?
    @ObservationIgnored private var flashTask: Task<Void, Never>?

    init() {
        let args = ProcessInfo.processInfo.arguments
        spin = Self.startSpin
        computer = TGStore.get(Self.modeKey) ?? true
        if args.contains("-orbs-reset") { TGStore.remove(Self.saveKey) }
        game = TGStore.get(Self.saveKey)
        // -orbs-moves N: a game N moves in, played by the computer against itself (for testing)
        if let i = args.firstIndex(of: "-orbs-moves"), i + 1 < args.count, let n = Int(args[i + 1]) {
            var g = OrbsGame()
            g.computer = args.contains("-orbs-computer")
            var rng = SystemRandomNumberGenerator()
            for _ in 0..<min(n, OrbsLines.count) { if let cell = OrbsBot.pick(g, using: &rng) { g.place(at: cell) } }
            game = g
        }
        scene.spin = spin
        scene.show(game, animated: false)
        refreshCursor()
        if game?.computer == true, game?.turn == 1 { computerTurn() }
    }

    // MARK: Who and what

    func name(_ player: Int) -> String {
        if game?.computer ?? computer { return player == 0 ? "You" : "Computer" }
        return player == 0 ? "Red" : "Blue"
    }

    var isOver: Bool { game?.isOver ?? false }

    /// The person holding the phone may place an orb where the cursor is.
    var canPlace: Bool {
        guard let game, !game.isOver, !thinking else { return false }
        return game.isEmpty(cursor)
    }

    /// A person's turn (not the computer's, not the end).
    var humanTurn: Bool {
        guard let game, !game.isOver else { return false }
        return !(game.computer && game.turn == 1)
    }

    // MARK: New game

    func start() {
        cancelHold()
        var g = OrbsGame()
        g.computer = computer
        game = g
        thinking = false
        flash = nil
        cursor = OrbsLines.index(1, 2, 2)
        scene.show(g, animated: false)
        refreshCursor()
        save()
    }

    /// Back to the New game screen.
    func leave() {
        cancelHold()
        game = nil
        thinking = false
        TGStore.remove(Self.saveKey)
        scene.show(nil, animated: false)
        refreshCursor()
    }

    private func save() { if let game { TGStore.set(Self.saveKey, game) } }

    // MARK: Spinning the cube

    /// Turns the cube with a finger: sideways about the screen's upright, up and down about its level.
    func spin(by move: CGSize) {
        let k: Float = 0.011
        let turn = simd_quatf(angle: Float(move.width) * k, axis: [0, 1, 0]) * simd_quatf(angle: Float(move.height) * k, axis: [1, 0, 0])
        spin = simd_normalize(turn * spin)
        scene.spin = spin
    }

    /// A pinch: closer or farther, within limits.
    func zoom(to value: Double) {
        zoom = min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, value))
        scene.zoom = zoom
    }

    /// The cube has been spun or zoomed away from how a game starts.
    var viewMoved: Bool {
        abs(zoom - 1) > 0.01 || abs(simd_dot(spin.vector, Self.startSpin.vector)) < 0.9999
    }

    /// Back to the starting spin and zoom.
    func resetView() {
        spin = Self.startSpin
        zoom = 1
        scene.glide(spin: spin, zoom: zoom)
    }

    // MARK: Moving the cursor

    struct Arrow: Identifiable {
        var id: Int
        /// Which way it points on screen (y down), one long.
        var way: CGVector
        /// How squarely the cube's direction faces the screen: 1 flat across it, 0 straight in.
        var flat: Double
        var step: (Int, Int, Int)
    }

    /// The ways the cursor can go now: the cube's six directions as they lie on screen, without
    /// those pointing mostly into the screen (spin the cube to reach them) or off the cube's edge.
    var arrows: [Arrow] {
        guard game != nil, !isOver else { return [] }
        let at = OrbsLines.place(cursor)
        var list: [Arrow] = []
        for axis in 0..<3 { for sign in [1, -1] {
            var unit = SIMD3<Float>(0, 0, 0)
            unit[axis] = Float(sign)
            let seen = spin.act(unit)
            let flat = Double((seen.x * seen.x + seen.y * seen.y).squareRoot())
            guard flat >= 0.4 else { continue }
            let step = (axis == 0 ? sign : 0, axis == 1 ? sign : 0, axis == 2 ? sign : 0)
            let to = (at.x + step.0, at.y + step.1, at.z + step.2)
            guard (0..<4).contains(to.0), (0..<4).contains(to.1), (0..<4).contains(to.2) else { continue }
            list.append(Arrow(id: axis * 2 + (sign > 0 ? 0 : 1), way: CGVector(dx: Double(seen.x) / flat, dy: -Double(seen.y) / flat), flat: flat, step: step))
        } }
        return list
    }

    /// A swipe on the right pad: the cursor steps one space the way of the swipe, as the cube lies
    /// on screen now.
    func swipe(_ move: CGVector) {
        let long = (move.dx * move.dx + move.dy * move.dy).squareRoot()
        guard long > 0 else { return }
        let best = arrows.map { (arrow: $0, match: ($0.way.dx * move.dx + $0.way.dy * move.dy) / long) }.max { $0.match < $1.match }
        guard let best, best.match >= 0.5 else { return }
        let at = OrbsLines.place(cursor)
        cursor = OrbsLines.index(at.x + best.arrow.step.0, at.y + best.arrow.step.1, at.z + best.arrow.step.2)
        UISelectionFeedbackGenerator().selectionChanged()
        refreshCursor()
    }

    private func refreshCursor() {
        guard let game, !game.isOver else { scene.cursor(at: cursor, player: nil, shown: false); return }
        scene.cursor(at: cursor, player: canPlace ? game.turn : nil, shown: true)
    }

    // MARK: Placing: rest a finger on the right pad

    func beginHold() {
        guard canPlace, hold == nil else { return }
        charging = true
        scene.charge(true, seconds: Self.holdSeconds)
        hold = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.holdSeconds))
            guard !Task.isCancelled, let self else { return }
            self.hold = nil
            self.endCharge()
            self.place()
        }
    }

    func cancelHold() {
        hold?.cancel()
        hold = nil
        if charging { endCharge() }
    }

    private func endCharge() {
        charging = false
        scene.charge(false, seconds: 0)
    }

    private func place() {
        guard canPlace, var g = game else { return }
        let who = g.turn
        guard let made = g.place(at: cursor) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        apply(g, by: who, made: made)
        if g.computer, !g.isOver { computerTurn() }
    }

    private func apply(_ g: OrbsGame, by who: Int, made: [Int]) {
        game = g
        scene.show(g, animated: true)
        refreshCursor()
        save()
        if g.isOver {
            TGSound.win.play()
        } else if !made.isEmpty {
            (made.count > 1 ? TGSound.goodTwice : TGSound.good).play()
        }
        if !made.isEmpty {
            flash = (who, made.count)
            flashTask?.cancel()
            flashTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.6))
                if !Task.isCancelled { self?.flash = nil }
            }
        }
    }

    private func computerTurn() {
        thinking = true
        refreshCursor()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.9))
            guard let self, self.thinking, var g = self.game, g.computer, g.turn == 1, !g.isOver else { return }
            var rng = SystemRandomNumberGenerator()
            guard let cell = OrbsBot.pick(g, using: &rng), let made = g.place(at: cell) else { return }
            self.thinking = false
            self.apply(g, by: 1, made: made)
        }
    }
}
