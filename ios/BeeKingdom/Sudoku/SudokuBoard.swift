import SwiftUI
import UIKit.UIGestureRecognizerSubclass

// The Sudoku grid: squares with numbers or notes, the highlights for the selected square and for
// Help, the green flash for a finished row, column or box and the gold ripple for a win.

/// How one square looks right now (the web's CSS classes for a .cell).
struct SudokuCellLook: Equatable {
    enum Fill { case paper, peer, same, selected, bad, unit, lock, why, target, wrong }
    enum Ring { case none, selected, lock, why, target, wrong }
    enum Ink { case entry, given, bad, why }

    var value = 0
    var notes = 0
    /// The selected square's number: the same number is picked out in notes.
    var highlight = 0
    var fill = Fill.paper
    var ring = Ring.none
    var ink = Ink.entry
    var crossed = false
    var flash = SudokuModel.Flash(run: 0, delay: 0, win: false)
    var label = ""
    var selected = false
}

struct SudokuBoardView: View {
    let model: SudokuModel
    @State private var frame = CGRect.zero

    var body: some View {
        if let game = model.game {
            let G = model.geom
            let looks = Self.looks(model: model, game: game, G: G)
            GeometryReader { box in
                let side = box.size.width, N = game.N
                VStack(spacing: 0) {
                    ForEach(0..<N, id: \.self) { r in
                        HStack(spacing: 0) {
                            ForEach(0..<N, id: \.self) { c in
                                let i = r * N + c
                                Button { model.select(i) } label: {
                                    SudokuCellView(look: looks[i], N: N, boardSide: side)
                                }
                                .buttonStyle(SudokuFlatButton())
                                .accessibilityLabel(looks[i].label)
                                .accessibilityAddTraits(looks[i].selected ? .isSelected : [])
                                .zIndex(looks[i].flash.run > 0 ? 1 : 0)
                            }
                        }
                    }
                }
                .background(TGTheme.paper)
                .overlay { SudokuGridLines(N: N, BR: G.BR, BC: G.BC).allowsHitTesting(false) }
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(TGTheme.lineStrong, lineWidth: 2).allowsHitTesting(false))
            }
            .aspectRatio(1, contentMode: .fit)
            .id(game.N)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sudoku grid")
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
            .background(SudokuCornerHold(board: frame, on: game.N == 9) { model.enterAdmin() })
        }
    }

    /// Works out every square's look, in the order the web's render() adds its classes.
    static func looks(model: SudokuModel, game S: SudokuGame, G: SudokuGeom) -> [SudokuCellLook] {
        let sel = model.sel >= 0 && model.sel < G.C ? model.sel : -1
        let sv = sel >= 0 ? S.vals[sel] : 0
        let help = model.help.flatMap { $0.target >= 0 ? $0 : nil }
        let flashes = model.flashes
        let showM = model.showMistakes
        func sees(_ i: Int, _ j: Int) -> Bool { G.ROW[i] == G.ROW[j] || G.COL[i] == G.COL[j] || G.BOX[i] == G.BOX[j] }

        return (0..<G.C).map { i in
            var look = SudokuCellLook()
            let v = S.vals[i]
            look.value = v
            look.notes = v == 0 ? S.notes[i] : 0
            look.highlight = sv
            if S.given[i] { look.ink = .given }
            let wrong = v != 0 && !S.given[i] && showM && v != S.sol[i]
            if let help {
                if help.unit.contains(i) { look.fill = .unit }
                else if help.kind == .naked && i != help.target && sees(i, help.target) { look.fill = .peer }
                if wrong && i != help.target {
                    look.ink = .bad
                    if look.fill != .unit { look.fill = .bad }
                }
                if help.lock?.contains(i) == true { look.fill = .lock; look.ring = .lock }
                if help.x.contains(i) { look.crossed = true }
                if help.why.contains(i) { look.fill = .why; look.ring = .why; look.ink = .why }
                if i == help.target {
                    look.fill = help.kind == .wrong ? .wrong : .target
                    look.ring = help.kind == .wrong ? .wrong : .target
                }
                look.selected = i == help.target
            } else {
                if sel >= 0 && i != sel && sees(i, sel) { look.fill = .peer }
                if sv != 0 && v == sv && i != sel { look.fill = .same }
                if i == sel && !S.done { look.fill = .selected; look.ring = .selected; look.selected = true }
                if wrong { look.ink = .bad; look.fill = .bad }
            }
            if let f = flashes[i] { look.flash = f }

            var label = "Row \(G.ROW[i] + 1) column \(G.COL[i] + 1), "
            if v != 0 {
                label += "\(v)" + (S.given[i] ? "" : wrong ? ", wrong" : "")
            } else if S.notes[i] != 0 {
                label += "notes " + (1...S.N).filter { S.notes[i] & (1 << $0) != 0 }.map(String.init).joined(separator: " ")
            } else {
                label += "empty"
            }
            look.label = label
            return look
        }
    }
}

/// A button that doesn't dim when pressed (the square's own highlight shows the tap).
struct SudokuFlatButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

private struct SudokuCellView: View, Equatable {
    var look: SudokuCellLook
    var N: Int
    var boardSide: CGFloat

    var body: some View {
        // the web sizes numbers from the screen's width; the board is the screen less 16 on each side
        let vw = (boardSide + 32) / 100
        let size: CGFloat = N == 9 ? min(28, max(17.6, 5.6 * vw)) : N == 6 ? min(38.4, max(24, 8.4 * vw)) : min(52.8, max(32, 12 * vw))
        let wait = max(0.001, look.flash.delay), total = look.flash.win ? 0.7 : 0.65
        let up = look.flash.win ? 0.4 : 0.35, peak = look.flash.win ? 1.12 : 1.08
        ZStack {
            fill
            if look.crossed { SudokuHatch().stroke(TGTheme.muted.opacity(0.28), lineWidth: 1) }
            (look.flash.win ? TGTheme.goldSoft : TGTheme.goodSoft)
                .keyframeAnimator(initialValue: 0.0, trigger: look.flash.run) { content, tint in
                    content.opacity(tint)
                } keyframes: { _ in
                    LinearKeyframe(0, duration: wait)
                    MoveKeyframe(1)
                    LinearKeyframe(1, duration: total * up)
                    CubicKeyframe(0, duration: total * (1 - up))
                }
            face(size: size)
            ring
        }
        .keyframeAnimator(initialValue: 1.0, trigger: look.flash.run) { content, scale in
            content.scaleEffect(scale)
        } keyframes: { _ in
            LinearKeyframe(1, duration: wait)
            CubicKeyframe(peak, duration: total * up)
            CubicKeyframe(1, duration: total * (1 - up))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Rectangle())
    }

    private var fill: Color {
        switch look.fill {
        case .paper, .target: TGTheme.paper
        case .peer: TGTheme.peer
        case .same: TGTheme.same
        case .selected, .unit: TGTheme.accentSoft
        case .bad, .wrong: TGTheme.badSoft
        case .lock: TGTheme.goodSoft
        case .why: TGTheme.goldSoft
        }
    }

    @ViewBuilder private var ring: some View {
        switch look.ring {
        case .none: EmptyView()
        case .selected: Rectangle().strokeBorder(TGTheme.accent, lineWidth: 2)
        case .lock: Rectangle().strokeBorder(TGTheme.good, lineWidth: 2)
        case .why: Rectangle().strokeBorder(TGTheme.gold, lineWidth: 2)
        case .wrong: Rectangle().strokeBorder(TGTheme.bad, lineWidth: 3)
        case .target: SudokuPulseRing()
        }
    }

    @ViewBuilder private func face(size: CGFloat) -> some View {
        if look.value != 0 {
            Text("\(look.value)")
                .font(.system(size: size, weight: look.ink == .why ? .bold : look.ink == .given ? .semibold : .regular))
                .foregroundStyle(look.ink == .given ? TGTheme.given : look.ink == .bad ? TGTheme.bad : look.ink == .why ? TGTheme.ink : TGTheme.entry)
                .minimumScaleFactor(0.5)
        } else if look.notes != 0 {
            SudokuNotes(notes: look.notes, highlight: look.highlight, N: N, vw: (boardSide + 32) / 100)
        }
    }
}

/// Pencil marks: each number in its own spot (3×3, 3×2 for 6×6, 2×2 for 4×4).
private struct SudokuNotes: View {
    var notes: Int
    var highlight: Int
    var N: Int
    var vw: CGFloat

    var body: some View {
        let size: CGFloat = N == 9 ? min(11.5, max(8, 2.3 * vw)) : N == 6 ? min(14.4, max(9.9, 3.1 * vw)) : min(18.4, max(12.8, 4.2 * vw))
        let cols = N == 4 ? 2 : 3, rows = N == 9 ? 3 : 2
        Canvas { context, area in
            let w = (area.width - 4) / CGFloat(cols), h = (area.height - 4) / CGFloat(rows)
            for d in 1...N where notes & (1 << d) != 0 {
                let on = d == highlight
                let text = Text("\(d)").font(.system(size: size, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? TGTheme.accent : TGTheme.note)
                let c = (d - 1) % cols, r = (d - 1) / cols
                context.draw(text, at: CGPoint(x: 2 + (CGFloat(c) + 0.5) * w, y: 2 + (CGFloat(r) + 0.5) * h))
            }
        }
    }
}

/// Thin diagonal lines over a square a number can't go in.
private struct SudokuHatch: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let step: CGFloat = 8.5 // the web's 6px stripes, measured across the diagonal
        var x = -rect.height
        while x < rect.width {
            p.move(to: CGPoint(x: x, y: rect.height))
            p.addLine(to: CGPoint(x: x + rect.height, y: 0))
            x += step
        }
        return p
    }
}

/// The outline on the square Help points at: it pulses twice, unless Reduce Motion is on.
private struct SudokuPulseRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var run = 0

    var body: some View {
        Rectangle().fill(.clear)
            .keyframeAnimator(initialValue: 3.0, trigger: run) { content, width in
                content.overlay(Rectangle().strokeBorder(TGTheme.accent, lineWidth: width))
            } keyframes: { _ in
                CubicKeyframe(5, duration: 0.7)
                CubicKeyframe(3, duration: 0.7)
                CubicKeyframe(5, duration: 0.7)
                CubicKeyframe(3, duration: 0.7)
            }
            .onAppear { if !reduceMotion { run += 1 } }
    }
}

/// The lines between squares: thin between squares, heavy between boxes.
private struct SudokuGridLines: View {
    var N: Int, BR: Int, BC: Int

    var body: some View {
        Canvas { context, size in
            let cell = size.width / CGFloat(N)
            for heavy in [false, true] {
                var path = Path()
                for k in 1..<N {
                    let p = (CGFloat(k) * cell).rounded()
                    if (k % BC == 0) == heavy { path.move(to: CGPoint(x: p, y: 0)); path.addLine(to: CGPoint(x: p, y: size.height)) }
                    if (k % BR == 0) == heavy { path.move(to: CGPoint(x: 0, y: p)); path.addLine(to: CGPoint(x: size.width, y: p)) }
                }
                context.stroke(path, with: .color(heavy ? TGTheme.lineStrong : TGTheme.line), lineWidth: heavy ? 2 : 1)
            }
        }
    }
}

// MARK: - The hidden admin gesture

/// Holding the four corner squares of the 9×9 board for a moment opens leaderboard admin, as on
/// the web. It only watches touches (on the window, so the squares still get their taps).
private struct SudokuCornerHold: UIViewRepresentable {
    var board: CGRect
    var on: Bool
    var action: () -> Void

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {
        view.isUserInteractionEnabled = false
        view.watcher.board = board
        view.watcher.on = on
        view.watcher.action = action
    }

    final class Probe: UIView {
        let watcher = Watcher(target: nil, action: nil)
        private weak var host: UIWindow?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            host?.removeGestureRecognizer(watcher)
            host = window
            window?.addGestureRecognizer(watcher)
        }
    }

    final class Watcher: UIGestureRecognizer {
        var board = CGRect.zero
        var on = false
        var action: () -> Void = {}
        private var touches: Set<UITouch> = []
        private var timer: Timer?

        override init(target: Any?, action: Selector?) {
            super.init(target: target, action: action)
            cancelsTouchesInView = false
            delaysTouchesBegan = false
            delaysTouchesEnded = false
        }

        private func check() {
            let ok = on && touches.count >= 4 && board.width > 0 && {
                var hit = Set<Int>()
                for t in touches {
                    let p = t.location(in: nil)
                    guard board.contains(p) else { continue }
                    let c = min(8, Int((p.x - board.minX) / (board.width / 9))), r = min(8, Int((p.y - board.minY) / (board.height / 9)))
                    hit.insert(r * 9 + c)
                }
                return [0, 8, 72, 80].allSatisfy(hit.contains)
            }()
            if ok && timer == nil {
                timer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.timer = nil
                        self?.action()
                    }
                }
            } else if !ok, let timer {
                timer.invalidate()
                self.timer = nil
            }
        }

        override func touchesBegan(_ new: Set<UITouch>, with event: UIEvent) { touches.formUnion(new); check() }
        override func touchesMoved(_ moved: Set<UITouch>, with event: UIEvent) { check() }
        override func touchesEnded(_ ended: Set<UITouch>, with event: UIEvent) { lift(ended) }
        override func touchesCancelled(_ ended: Set<UITouch>, with event: UIEvent) { lift(ended) }

        private func lift(_ ended: Set<UITouch>) {
            touches.subtract(ended)
            check()
            if touches.isEmpty { state = .failed }
        }

        override func reset() {
            touches = []
            timer?.invalidate()
            timer = nil
        }

        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    }
}
