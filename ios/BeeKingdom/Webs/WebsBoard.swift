import SwiftUI

/// The board: letters hung on a web. Found words are joined by silk, the bridge by honey-gold silk.
struct WebsBoardView: View {
    let model: WebsModel
    let puzzle: WebsPuzzle
    let game: WebsGame
    let cell: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var touch: CGPoint?
    @State private var last: CGPoint = .zero

    private func center(_ c: Int) -> CGPoint {
        CGPoint(x: (CGFloat(c % puzzle.cols) + 0.5) * cell, y: (CGFloat(c / puzzle.cols) + 0.5) * cell)
    }

    /// The letter at a point. Only near its middle, so a drag between two corners doesn't pick up
    /// the letters beside it.
    private func letter(at p: CGPoint, within reach: CGFloat) -> Int? {
        let x = Int((p.x / cell).rounded(.down)), y = Int((p.y / cell).rounded(.down))
        guard x >= 0, y >= 0, x < puzzle.cols, y < puzzle.rows else { return nil }
        let c = y * puzzle.cols + x, m = center(c)
        return hypot(p.x - m.x, p.y - m.y) <= cell * reach ? c : nil
    }

    var body: some View {
        let letters = Array(puzzle.letters)
        let found = puzzle.all.filter(game.isFound)
        let owner = Dictionary(found.flatMap { w in w.cells.map { ($0, w) } }, uniquingKeysWith: { a, _ in a })
        let hinted = game.hint.flatMap { h in puzzle.all.first { $0.text == h.word } }
        ZStack {
            WebsOrb(spokes: 16, rounds: 9)
            ForEach(found, id: \.text) { w in
                WebsThread(points: w.cells.map(center), color: w == puzzle.bridge ? WebsTheme.bridge : WebsTheme.silk,
                           line: w == puzzle.bridge ? WebsTheme.bridgeLine : WebsTheme.silkLine, width: cell * 0.24, drawn: !reduceMotion)
            }
            if let hinted, game.hint?.ordered == true {
                WebsPolyline(points: hinted.cells.map(center))
                    .stroke(WebsTheme.hint, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [2, 7]))
            }
            WebsPolyline(points: model.path.map(center))
                .stroke(Theme.accent.opacity(0.75), style: StrokeStyle(lineWidth: cell * 0.2, lineCap: .round, lineJoin: .round))
            ForEach(letters.indices, id: \.self) { c in
                tile(c, String(letters[c]), owner: owner[c], ringed: hinted?.cells.contains(c) == true, first: game.hint?.ordered == true && hinted?.cells.first == c)
                    .position(center(c))
            }
        }
        .frame(width: cell * CGFloat(puzzle.cols), height: cell * CGFloat(puzzle.rows))
        .contentShape(Rectangle())
        .gesture(drag)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Board, \(game.found.count) of \(puzzle.all.count) words found")
    }

    private func tile(_ c: Int, _ letter: String, owner: WebsWord?, ringed: Bool, first: Bool) -> some View {
        let picked = model.path.contains(c) || model.pressed == c
        let bridge = owner == puzzle.bridge
        let fill: Color = owner != nil ? (bridge ? WebsTheme.bridge : WebsTheme.silk) : picked ? Theme.accent : Theme.panel
        let edge: Color = owner != nil ? (bridge ? WebsTheme.bridgeLine : WebsTheme.silkLine) : ringed ? WebsTheme.hint : Theme.line
        let ink: Color = owner != nil ? (bridge ? Theme.Card.ink : Theme.ink) : picked ? Theme.onAccent : Theme.ink
        return ZStack {
            Circle().fill(fill)
            Circle().strokeBorder(edge, style: StrokeStyle(lineWidth: ringed ? 3 : 1.2, dash: ringed && !first ? [5, 3.5] : []))
            Text(letter).font(.custom(Fell.roman, fixedSize: cell * 0.5)).foregroundStyle(ink)
        }
        .frame(width: cell * 0.82, height: cell * 0.82)
        .scaleEffect(picked && !reduceMotion ? 1.08 : 1)
        .animation(.easeOut(duration: 0.12), value: picked)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: owner?.text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(letter)
        .accessibilityValue(spoken(c, owner: owner, ringed: ringed))
        .accessibilityHint(owner == nil && !game.done ? (model.path.last == c && model.path.count > 1 ? "Finishes the word" : "Adds this letter") : "")
        .accessibilityAddTraits(owner == nil && !game.done ? .isButton : [])
        .accessibilityAction { model.tap(c) }
    }

    private func spoken(_ c: Int, owner: WebsWord?, ringed: Bool) -> String {
        var parts = ["row \(c / puzzle.cols + 1), column \(c % puzzle.cols + 1)"]
        if let owner { parts.append("in " + owner.text.lowercased()) }
        if let at = model.path.firstIndex(of: c) { parts.append("picked, letter \(at + 1)") }
        if ringed { parts.append("ringed by the hint") }
        return parts.joined(separator: ", ")
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                if touch != v.startLocation {
                    touch = v.startLocation
                    last = v.startLocation
                    WebsHaptics.prepare()
                    model.down(letter(at: v.startLocation, within: 0.6))
                }
                // step along the way, so a quick swipe doesn't jump over a letter
                let far = hypot(v.location.x - last.x, v.location.y - last.y)
                let steps = max(1, Int(far / (cell * 0.2)))
                for i in 1...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    let p = CGPoint(x: last.x + (v.location.x - last.x) * t, y: last.y + (v.location.y - last.y) * t)
                    if let c = letter(at: p, within: 0.42) { model.move(c) }
                }
                last = v.location
            }
            .onEnded { _ in
                touch = nil
                model.up()
            }
    }
}

struct WebsPolyline: Shape {
    var points: [CGPoint]
    func path(in rect: CGRect) -> Path {
        var p = Path()
        if points.count > 1 { p.addLines(points) }
        return p
    }
}

/// A found word's silk, spun from its first letter to its last.
private struct WebsThread: View {
    let points: [CGPoint]
    let color: Color
    let line: Color
    let width: CGFloat
    let drawn: Bool
    @State private var spun: CGFloat = 0

    var body: some View {
        let shape = WebsPolyline(points: points).trim(from: 0, to: drawn ? spun : 1)
        ZStack {
            shape.stroke(line, style: StrokeStyle(lineWidth: width + 2.4, lineCap: .round, lineJoin: .round))
            shape.stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.12 * Double(points.count))) { spun = 1 } }
        .accessibilityHidden(true)
    }
}
