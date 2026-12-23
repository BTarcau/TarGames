import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

// The Trail board: a patch of soil with twigs for walls and a painted earthworm for the trail
// (TrailLook.swift). The touches are read by a UIKit gesture recognizer so that every finger is
// seen: one finger draws, a second one cancels the stroke.

struct TrailBoardView: View {
    let model: TrailModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let g = model.game
        let plain = TrailTheme.plain
        ZStack {
            if plain {
                Canvas { context, size in
                    if let g { Self.drawPlain(g, in: &context, size: size) }
                }
            } else {
                Canvas { context, size in
                    if let g { Self.drawGround(g, dark: scheme == .dark, in: &context, size: size) }
                }
                if let g, !g.path.isEmpty {
                    TrailWorm(cells: g.path, columns: g.N, filled: CGFloat(g.path.count))
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: g.path.count)
                }
                Canvas { context, size in
                    if let g { Self.drawNumbers(g, in: &context, size: size) }
                }
            }
        }
        .overlay { TrailTouchSurface(model: model) }
        .padding(plain ? 2 : 4)
        .background(plain ? TGTheme.paper : Theme.Card.trackLine)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(plain ? TGTheme.lineStrong : Color(hex: 0x3a2716), lineWidth: 2))
        .shadow(color: .black.opacity(plain ? 0 : 0.4), radius: 6, y: 3)
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(g.map { "Trail board, \($0.path.count) of \($0.cells) squares filled" } ?? "Trail board")
        .accessibilityValue(g.map(Self.spoken) ?? "")
        .accessibilityHint("Drag from the 1 through every square. With VoiceOver, use the actions to move one square at a time.")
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
        if let h = g.head { parts.append((TrailTheme.plain ? "Trail ends at " : "The worm's head is at ") + place(h)) } else { parts.append(TrailTheme.plain ? "No trail yet" : "No worm yet") }
        let next = g.nextNumber
        if let c = g.nums.firstIndex(of: next) { parts.append("\(next) is at " + place(c)) }
        if let h = g.head {
            let sides = [("above", h - g.N, h / g.N > 0), ("below", h + g.N, h / g.N < g.N - 1),
                         ("left", h - 1, h % g.N > 0), ("right", h + 1, h % g.N < g.N - 1)]
            let blocked = sides.filter { side in
                side.2 && g.walls.contains { ($0[0] == h && $0[1] == side.1) || ($0[1] == h && $0[0] == side.1) }
            }.map(\.0)
            if !blocked.isEmpty { parts.append((TrailTheme.plain ? "Wall " : "Twig ") + blocked.joined(separator: " and ")) }
        }
        return parts.joined(separator: ". ")
    }

    /// The Classic look, drawn as the web draws its SVG (each square is 100 units): tinted squares,
    /// a grid, walls, the trail as one thick line and the numbers on discs.
    private static func drawPlain(_ g: TrailGame, in context: inout GraphicsContext, size: CGSize) {
        let N = g.N, u = min(size.width, size.height) / CGFloat(N * 100)
        func center(_ c: Int) -> CGPoint { CGPoint(x: (CGFloat(c % N) * 100 + 50) * u, y: (CGFloat(c / N) * 100 + 50) * u) }
        let on = Set(g.path)
        let trail = g.done ? TGTheme.good : TGTheme.accent

        var filled = Path()
        for c in g.path { filled.addRect(CGRect(x: CGFloat(c % N) * 100 * u, y: CGFloat(c / N) * 100 * u, width: 100 * u, height: 100 * u)) }
        context.fill(filled, with: .color(g.done ? TGTheme.goodSoft : TGTheme.accentSoft))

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

    /// The soil, the squares the worm has turned over, the grid and the twigs.
    private static func drawGround(_ g: TrailGame, dark: Bool, in context: inout GraphicsContext, size: CGSize) {
        let N = g.N, side = min(size.width, size.height) / CGFloat(N), full = side * CGFloat(N)
        let whole = CGRect(x: 0, y: 0, width: full, height: full)
        context.draw(Image("TrailSoil"), in: whole)
        if dark { context.fill(Path(whole), with: .color(.black.opacity(0.38))) }

        var turned = Path()
        for c in g.path { turned.addRect(CGRect(x: CGFloat(c % N) * side, y: CGFloat(c / N) * side, width: side, height: side)) }
        context.fill(turned, with: .color(g.done ? Color(hex: 0x6b7a3a).opacity(0.38) : Color(hex: 0x5a3518).opacity(0.5)))

        var grid = Path()
        for k in 1..<N {
            let p = CGFloat(k) * side
            grid.move(to: CGPoint(x: p, y: 0)); grid.addLine(to: CGPoint(x: p, y: full))
            grid.move(to: CGPoint(x: 0, y: p)); grid.addLine(to: CGPoint(x: full, y: p))
        }
        context.stroke(grid, with: .color(Color(hex: 0x3a2716).opacity(dark ? 0.6 : 0.3)), lineWidth: 1)

        // twigs: the border line between squares a and b (a is above or left of b)
        guard !g.walls.isEmpty else { return }
        let twig = context.resolve(Image("TrailTwig")), thick = side * 0.19
        for w in g.walls where w.count == 2 {
            let a = w[0], across = w[1] != a + 1
            let col = CGFloat(a % N), row = CGFloat(a / N)
            var c = context
            c.translateBy(x: (col + (across ? 0.5 : 1)) * side, y: (row + (across ? 1 : 0.5)) * side)
            // turned end for end now and then, so they don't all look the same
            c.rotate(by: .degrees((across ? 0 : 90) + (a % 2 == 0 ? 0 : 180)))
            let box = CGRect(x: -side * 0.56, y: -thick / 2, width: side * 1.12, height: thick)
            c.fill(Path(roundedRect: box.insetBy(dx: -side * 0.02, dy: -side * 0.02), cornerRadius: thick / 2), with: .color(Theme.Card.paper.opacity(dark ? 0.55 : 0.7)))
            c.draw(twig, in: box)
        }
    }

    private static func drawNumbers(_ g: TrailGame, in context: inout GraphicsContext, size: CGSize) {
        let N = g.N, u = min(size.width, size.height) / CGFloat(N * 100)
        let on = Set(g.path), next = g.nextNumber
        for c in 0..<g.cells where g.nums[c] != 0 {
            let p = CGPoint(x: (CGFloat(c % N) * 100 + 50) * u, y: (CGFloat(c / N) * 100 + 50) * u)
            let hit = on.contains(c), isNext = !g.done && g.nums[c] == next
            let r = (isNext ? 34 : hit ? 27 : 30) * u
            let disc = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
            var lifted = context
            lifted.addFilter(.shadow(color: .black.opacity(0.35), radius: 3 * u, y: 3 * u))
            lifted.fill(disc, with: .color(hit ? Theme.Card.honeyInner : Theme.Card.paper))
            context.stroke(disc, with: .color(isNext ? Color(hex: 0xb8431c) : hit ? Theme.Card.honeyLine : Theme.Card.trackLine), lineWidth: (isNext ? 7 : 3.5) * u)
            // not IM Fell here: its 1 is an I, and an 11 must not read as II
            context.draw(Text("\(g.nums[c])").font(.system(size: (hit ? 34 : 38) * u, weight: .semibold, design: .serif)).foregroundStyle(Theme.Card.ink), at: p, anchor: .center)
        }
    }
}

/// The earthworm along the squares it has filled. `filled` animates, so it stretches into each new square.
private struct TrailWorm: View, @preconcurrency Animatable {
    var cells: [Int]
    var columns: Int
    var filled: CGFloat

    var animatableData: CGFloat {
        get { filled }
        set { filled = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height) / CGFloat(columns)
            let line = TrailLine(cells: cells, columns: columns, side: side)
            TrailWormArt.draw(in: &context, line: line, length: line.length(filling: filled), width: side * 0.46)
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
        }

        func moved(_ touches: Set<UITouch>, all: Set<UITouch>, in view: UIView) {
            if let drawing, all.count == 1, touches.contains(drawing) { model.pointerMove(cell(drawing, in: view)) }
        }

        func ended(_ touches: Set<UITouch>, all: Set<UITouch>, in view: UIView) {
            if let d = drawing, touches.contains(d) {
                drawing = nil
                model.endDrag()
            }
            if all.isEmpty { model.allFingersUp() }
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
