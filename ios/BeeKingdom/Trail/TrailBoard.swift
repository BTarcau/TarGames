import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

// The Trail board: drawn as the web draws its SVG (each square is 100 units), with the touches
// read by a UIKit gesture recognizer so that every finger is seen: one finger draws, a second
// one cancels the stroke, and four held on the corner squares open admin mode.

struct TrailBoardView: View {
    let model: TrailModel

    var body: some View {
        let g = model.game
        Canvas { context, size in
            if let g { Self.draw(g, in: &context, size: size) }
        }
        .overlay { TrailTouchSurface(model: model) }
        .padding(2)
        .background(TGTheme.paper)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(TGTheme.lineStrong, lineWidth: 2))
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(g.map { "Trail board, \($0.path.count) of \($0.cells) squares filled" } ?? "Trail board")
        .accessibilityValue(g.map(Self.spoken) ?? "")
        .accessibilityHint("Drag from the 1 through every square. With VoiceOver, use the actions to move the trail one square at a time.")
        .accessibilityAction(named: "Move up") { announce(model.nudge(dx: 0, dy: -1)) }
        .accessibilityAction(named: "Move down") { announce(model.nudge(dx: 0, dy: 1)) }
        .accessibilityAction(named: "Move left") { announce(model.nudge(dx: -1, dy: 0)) }
        .accessibilityAction(named: "Move right") { announce(model.nudge(dx: 1, dy: 0)) }
    }

    private func announce(_ moved: Bool) {
        let text = moved ? (model.game.map(Self.spoken) ?? "") : "Can't go that way"
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    /// Where the trail's end is and where the next number is, for VoiceOver.
    private static func spoken(_ g: TrailGame) -> String {
        func place(_ c: Int) -> String { "row \(c / g.N + 1), column \(c % g.N + 1)" }
        if g.done { return "Solved" }
        var parts: [String] = []
        if let h = g.head { parts.append("Trail ends at " + place(h)) } else { parts.append("No trail yet") }
        let next = g.nextNumber
        if let c = g.nums.firstIndex(of: next) { parts.append("\(next) is at " + place(c)) }
        if let h = g.head {
            let sides = [("above", h - g.N, h / g.N > 0), ("below", h + g.N, h / g.N < g.N - 1),
                         ("left", h - 1, h % g.N > 0), ("right", h + 1, h % g.N < g.N - 1)]
            let blocked = sides.filter { side in
                side.2 && g.walls.contains { ($0[0] == h && $0[1] == side.1) || ($0[1] == h && $0[0] == side.1) }
            }.map(\.0)
            if !blocked.isEmpty { parts.append("Wall " + blocked.joined(separator: " and ")) }
        }
        return parts.joined(separator: ". ")
    }

    private static func draw(_ g: TrailGame, in context: inout GraphicsContext, size: CGSize) {
        let N = g.N, u = min(size.width, size.height) / CGFloat(N * 100)
        func center(_ c: Int) -> CGPoint { CGPoint(x: (CGFloat(c % N) * 100 + 50) * u, y: (CGFloat(c / N) * 100 + 50) * u) }
        let on = Set(g.path)
        let trail = g.done ? TGTheme.good : TGTheme.accent

        // squares on the trail
        var filled = Path()
        for c in g.path { filled.addRect(CGRect(x: CGFloat(c % N) * 100 * u, y: CGFloat(c / N) * 100 * u, width: 100 * u, height: 100 * u)) }
        context.fill(filled, with: .color(g.done ? TGTheme.goodSoft : TGTheme.accentSoft))

        // grid
        var grid = Path()
        for k in 1..<N {
            let p = CGFloat(k) * 100 * u, full = CGFloat(N) * 100 * u
            grid.move(to: CGPoint(x: p, y: 0)); grid.addLine(to: CGPoint(x: p, y: full))
            grid.move(to: CGPoint(x: 0, y: p)); grid.addLine(to: CGPoint(x: full, y: p))
        }
        context.stroke(grid, with: .color(TGTheme.line), lineWidth: max(1, 2 * u))

        // walls: the border line between squares a and b (a is above or left of b)
        var walls = Path()
        for w in g.walls where w.count == 2 {
            let a = w[0], b = w[1], ar = CGFloat(a / N), ac = CGFloat(a % N)
            if b == a + 1 {
                walls.move(to: CGPoint(x: (ac + 1) * 100 * u, y: ar * 100 * u))
                walls.addLine(to: CGPoint(x: (ac + 1) * 100 * u, y: (ar + 1) * 100 * u))
            } else {
                walls.move(to: CGPoint(x: ac * 100 * u, y: (ar + 1) * 100 * u))
                walls.addLine(to: CGPoint(x: (ac + 1) * 100 * u, y: (ar + 1) * 100 * u))
            }
        }
        context.stroke(walls, with: .color(TGTheme.ink), style: StrokeStyle(lineWidth: 12 * u, lineCap: .round))

        // the trail
        if let first = g.path.first {
            var line = Path()
            line.move(to: center(first))
            for c in g.path.dropFirst() { line.addLine(to: center(c)) }
            if g.path.count == 1 { line.addLine(to: center(first)) }
            var faint = context
            faint.opacity = 0.9
            faint.stroke(line, with: .color(trail), style: StrokeStyle(lineWidth: (N > 8 ? 40 : 44) * u, lineCap: .round, lineJoin: .round))
        }
        if let h = g.head, !g.done {
            let p = center(h)
            context.fill(Path(ellipseIn: CGRect(x: p.x - 16 * u, y: p.y - 16 * u, width: 32 * u, height: 32 * u)), with: .color(TGTheme.accent))
        }

        // the numbers
        let next = g.nextNumber
        for c in 0..<g.cells where g.nums[c] != 0 {
            let p = center(c), hit = on.contains(c), isNext = !g.done && g.nums[c] == next
            let disc = Path(ellipseIn: CGRect(x: p.x - 31 * u, y: p.y - 31 * u, width: 62 * u, height: 62 * u))
            context.fill(disc, with: .color(hit ? trail : TGTheme.paper))
            context.stroke(disc, with: .color(isNext ? TGTheme.gold : (hit ? trail : TGTheme.lineStrong)), lineWidth: (isNext ? 7 : 4) * u)
            context.draw(Text("\(g.nums[c])").font(.system(size: 40 * u, weight: .bold)).foregroundStyle(hit ? TGTheme.onAccent : TGTheme.ink),
                         at: p, anchor: .center)
        }
    }
}

// MARK: - Touches

private struct TrailTouchSurface: UIViewRepresentable {
    let model: TrailModel

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        view.isAccessibilityElement = false
        let fingers = TrailFingers()
        fingers.fingersDelegate = context.coordinator
        view.addGestureRecognizer(fingers)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}

    @MainActor final class Coordinator {
        let model: TrailModel
        private var drawing: UITouch?
        private var cornerTimer: Timer?

        init(model: TrailModel) { self.model = model }

        private func cell(_ touch: UITouch, in view: UIView) -> Int {
            guard let N = model.game?.N, view.bounds.width > 0, view.bounds.height > 0 else { return -1 }
            let p = touch.location(in: view)
            let col = Int((p.x / view.bounds.width * CGFloat(N)).rounded(.down)), row = Int((p.y / view.bounds.height * CGFloat(N)).rounded(.down))
            return (col < 0 || row < 0 || col >= N || row >= N) ? -1 : row * N + col
        }

        func began(_ touches: Set<UITouch>, all: Set<UITouch>, in view: UIView) {
            if all.count >= 2 {
                drawing = nil
                model.secondFinger()
            } else if let touch = touches.first {
                drawing = touch
                model.pointerDown(cell(touch, in: view))
            }
            cornerCheck(all, in: view)
        }

        func moved(_ touches: Set<UITouch>, all: Set<UITouch>, in view: UIView) {
            if let drawing, all.count == 1, touches.contains(drawing) { model.pointerMove(cell(drawing, in: view)) }
            cornerCheck(all, in: view)
        }

        func ended(_ touches: Set<UITouch>, all: Set<UITouch>, in view: UIView) {
            if let d = drawing, touches.contains(d) {
                drawing = nil
                model.endDrag()
            }
            if all.count < 4 { stopCornerTimer() }
            if all.isEmpty { model.allFingersUp() }
        }

        /// Admin gesture: four fingers held on the four corner squares for a little under a second.
        private func cornerCheck(_ all: Set<UITouch>, in view: UIView) {
            var ok = false
            if all.count >= 4, let N = model.game?.N {
                let hit = Set(all.map { cell($0, in: view) })
                ok = [0, N - 1, N * (N - 1), N * N - 1].allSatisfy(hit.contains)
            }
            if ok, cornerTimer == nil {
                cornerTimer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: false) { [weak self] _ in
                    Task { @MainActor in
                        self?.cornerTimer = nil
                        self?.model.enterAdmin()
                    }
                }
            } else if !ok { stopCornerTimer() }
        }

        private func stopCornerTimer() {
            cornerTimer?.invalidate()
            cornerTimer = nil
        }
    }
}

/// Reports every finger on the board as it lands, moves and lifts. It begins at once, so the
/// page behind doesn't scroll while a trail is being drawn.
private final class TrailFingers: UIGestureRecognizer {
    weak var fingersDelegate: TrailTouchSurface.Coordinator?
    private var active = Set<UITouch>()

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        active.formUnion(touches)
        state = state == .possible ? .began : .changed
        if let view { fingersDelegate?.began(touches, all: active, in: view) }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .changed
        if let view { fingersDelegate?.moved(touches, all: active, in: view) }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lifted(touches, cancelled: false) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lifted(touches, cancelled: true) }

    private func lifted(_ touches: Set<UITouch>, cancelled: Bool) {
        active.subtract(touches)
        if let view { fingersDelegate?.ended(touches, all: active, in: view) }
        state = active.isEmpty ? (cancelled ? .cancelled : .ended) : .changed
    }

    override func reset() {
        if !active.isEmpty, let view {
            let left = active
            active.removeAll()
            fingersDelegate?.ended(left, all: [], in: view)
        }
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { true }
}
