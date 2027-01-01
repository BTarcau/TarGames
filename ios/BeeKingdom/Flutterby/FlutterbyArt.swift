import SwiftUI

// Flutterby's tiles, in Bee Kingdom's old-print look: cream paper tiles that stay cream in dark
// mode, each with one big flat shape and a dark ink outline. The six shapes are picked to have
// outlines nobody can mix up, even small, and the colors differ in lightness as well as hue.

enum FlutterbyShape: Int, CaseIterable {
    case comb, bee, spider, sun, butterfly, toadstool

    var name: String {
        switch self {
        case .comb: "honeycomb"
        case .bee: "bee"
        case .spider: "spider"
        case .sun: "sun"
        case .butterfly: "butterfly"
        case .toadstool: "toadstool"
        }
    }

    /// The outline on a 100 × 100 square. Parts may overlap: the ink goes on first, then the color over it.
    var outline: Path {
        var p = Path()
        switch self {
        case .comb:
            for k in 0..<6 {
                let a = Double(k) * .pi / 3 - .pi / 2
                let at = CGPoint(x: 50 + 44 * cos(a), y: 50 + 44 * sin(a))
                if k == 0 { p.move(to: at) } else { p.addLine(to: at) }
            }
            p.closeSubpath()
        case .bee:
            // seen from the side, flying left: one fat body (the wings are paper, drawn in `draw`)
            p.addEllipse(in: CGRect(x: 8, y: 38, width: 80, height: 50))
        case .spider:
            // seen from above: a big round body and a small head (the legs are ink, drawn in `draw`)
            p.addEllipse(in: CGRect(x: 24, y: 37, width: 52, height: 56))
            p.addEllipse(in: CGRect(x: 35, y: 16, width: 30, height: 29))
        case .sun:
            // a round face with eight separate rays
            p.addEllipse(in: CGRect(x: 26, y: 26, width: 48, height: 48))
            for k in 0..<8 {
                let a = Double(k) * .pi / 4
                func at(_ out: Double, _ across: Double) -> CGPoint {
                    CGPoint(x: 50 + out * cos(a) - across * sin(a), y: 50 + out * sin(a) + across * cos(a))
                }
                p.move(to: at(49, 0)); p.addLine(to: at(33.5, 8)); p.addLine(to: at(33.5, -8)); p.closeSubpath()
            }
        case .butterfly:
            for side in [1.0, -1.0] {
                func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: 50 + side * x, y: y) }
                // the big upper wing, then the small lower one
                p.move(to: at(2, 50))
                p.addCurve(to: at(46, 14), control1: at(8, 24), control2: at(30, 6))
                p.addCurve(to: at(2, 54), control1: at(54, 40), control2: at(34, 58))
                p.closeSubpath()
                p.move(to: at(2, 50))
                p.addCurve(to: at(31, 88), control1: at(32, 48), control2: at(46, 72))
                p.addCurve(to: at(2, 62), control1: at(18, 98), control2: at(6, 82))
                p.closeSubpath()
            }
        case .toadstool:
            p.move(to: CGPoint(x: 38, y: 52))
            p.addLine(to: CGPoint(x: 62, y: 52))
            p.addCurve(to: CGPoint(x: 68, y: 94), control1: CGPoint(x: 61, y: 70), control2: CGPoint(x: 64, y: 84))
            p.addLine(to: CGPoint(x: 32, y: 94))
            p.addCurve(to: CGPoint(x: 38, y: 52), control1: CGPoint(x: 36, y: 84), control2: CGPoint(x: 39, y: 70))
            p.closeSubpath()
            p.move(to: CGPoint(x: 5, y: 54))
            p.addCurve(to: CGPoint(x: 50, y: 7), control1: CGPoint(x: 5, y: 26), control2: CGPoint(x: 24, y: 7))
            p.addCurve(to: CGPoint(x: 95, y: 54), control1: CGPoint(x: 76, y: 7), control2: CGPoint(x: 95, y: 26))
            p.addQuadCurve(to: CGPoint(x: 5, y: 54), control: CGPoint(x: 50, y: 66))
            p.closeSubpath()
        }
        return p
    }

    /// Draws the shape in a color, filling a 100 x 100 square, with its ink outline and details.
    func draw(in ctx: GraphicsContext, color: Color) {
        let ink = Theme.Card.ink, paper = Theme.Card.paper
        let outline = outline
        let round = StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round)
        switch self {
        case .bee:
            var sting = Path()
            sting.move(to: CGPoint(x: 84, y: 56)); sting.addLine(to: CGPoint(x: 99, y: 63)); sting.addLine(to: CGPoint(x: 84, y: 70)); sting.closeSubpath()
            ctx.fill(sting, with: .color(ink))
            // two wings, up and back
            for (x, y, w, h, turn) in [(66.0, 26.0, 25.0, 44.0, 38.0), (45.0, 23.0, 27.0, 46.0, 4.0)] {
                let wing = Path(ellipseIn: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
                    .applying(CGAffineTransform(translationX: x, y: y).rotated(by: turn * .pi / 180))
                ctx.stroke(wing, with: .color(ink), lineWidth: 9)
                ctx.fill(wing, with: .color(paper))
            }
        case .spider:
            var legs = Path()
            for side in [1.0, -1.0] {
                func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: 50 + side * x, y: y) }
                // hip, knee and foot of each leg
                for (hip, knee, foot) in [(at(12, 42), at(33, 24), at(31, 4)), (at(18, 48), at(42, 38), at(48, 20)),
                                          (at(20, 62), at(43, 62), at(48, 80)), (at(16, 74), at(36, 80), at(36, 97))] {
                    legs.move(to: hip); legs.addLine(to: knee); legs.addLine(to: foot)
                }
            }
            ctx.stroke(legs, with: .color(ink), style: StrokeStyle(lineWidth: 6.5, lineCap: .round, lineJoin: .round))
        default: break
        }
        ctx.stroke(outline, with: .color(ink), style: round)
        ctx.fill(outline, with: .color(color))
        switch self {
        case .bee:
            var stripes = ctx
            stripes.clip(to: outline)
            for x in [44.0, 64.0] { stripes.fill(Path(CGRect(x: x, y: 30, width: 10, height: 64)), with: .color(ink)) }
            ctx.fill(Path(ellipseIn: CGRect(x: 19, y: 53, width: 10, height: 11)), with: .color(ink))
        case .spider:
            for x in [41.0, 52.0] { ctx.fill(Path(ellipseIn: CGRect(x: x, y: 23, width: 7.5, height: 7.5)), with: .color(ink)) }
        case .toadstool:
            for spot in [CGRect(x: 42, y: 17, width: 17, height: 15), CGRect(x: 19, y: 33, width: 14, height: 13), CGRect(x: 67, y: 33, width: 14, height: 13)] {
                ctx.fill(Path(ellipseIn: spot), with: .color(paper))
            }
        case .butterfly:
            var body = Path(), feelers = Path()
            body.addRoundedRect(in: CGRect(x: 45.5, y: 30, width: 9, height: 50), cornerSize: CGSize(width: 4.5, height: 4.5))
            for side in [1.0, -1.0] {
                feelers.move(to: CGPoint(x: 50, y: 33))
                feelers.addQuadCurve(to: CGPoint(x: 50 + side * 13, y: 9), control: CGPoint(x: 50 + side * 3, y: 15))
            }
            ctx.fill(body, with: .color(ink))
            ctx.stroke(feelers, with: .color(ink), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        default: break
        }
    }
}

/// A shape on its own, without a tile.
struct FlutterbyShapeView: View {
    let shape: FlutterbyShape
    let color: Color
    var size: CGFloat

    var body: some View {
        Canvas { ctx, box in
            let s = box.width / 100
            // a little inside the square, so the ink round the tips isn't cut off
            ctx.translateBy(x: 50 * s, y: 50 * s)
            ctx.scaleBy(x: s * 0.92, y: s * 0.92)
            ctx.translateBy(x: -50, y: -50)
            shape.draw(in: ctx, color: color)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The butterfly, the game's emblem, as a player's badge.
struct FlutterbyBadge: View {
    let color: Color
    var size: CGFloat = 26

    var body: some View {
        Circle().fill(Theme.Card.paper)
            .overlay(Circle().strokeBorder(color, lineWidth: max(1.5, size * 0.07)))
            .overlay(FlutterbyShapeView(shape: .butterfly, color: color, size: size * 0.72))
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
            .accessibilityHidden(true)
    }
}

/// A butterfly that beats its wings. Still when Reduce Motion is on.
struct FlutterbyFlutter: View {
    let color: Color
    var size: CGFloat
    /// Wing beats a second.
    var beats = 0.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { time in
            let t = time.date.timeIntervalSinceReferenceDate
            FlutterbyShapeView(shape: .butterfly, color: color, size: size)
                .scaleEffect(x: reduceMotion ? 1 : 0.8 + 0.2 * cos(t * beats * 2 * .pi))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Flies along a finished row and off the table, trailing pixie dust that makes the tiles glow.
struct FlutterbyFlight: View {
    /// A straight way over a row: left to right, or up a column.
    struct Path {
        var from: CGPoint, to: CGPoint

        /// Seconds after the start when the dust comes down on a point of the row.
        func reaches(_ p: CGPoint) -> Double {
            let length = max(1, abs(to.x - from.x) + abs(to.y - from.y))
            return rest + 0.08 + crossing * (abs(p.x - from.x) + abs(p.y - from.y)) / length
        }

        var up: Bool { from.x == to.x }
    }

    let color: Color
    let start: Date
    let path: Path
    var size: CGFloat = 84
    /// Seconds for the last tile to land first, to cross, that a grain of dust lasts, and that a tile glows.
    nonisolated static let rest = 0.3, crossing = 2.0, dust = 1.1, glow = 1.0
    /// From the tiles landing until every one has stopped glowing.
    static let whole = rest + crossing + dust
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func path(over row: [CGPoint], in size: CGSize) -> Path {
        guard let a = row.first, let b = row.last else { return Path(from: .zero, to: .zero) }
        return abs(a.x - b.x) > abs(a.y - b.y)
            ? Path(from: CGPoint(x: -60, y: a.y), to: CGPoint(x: size.width + 60, y: a.y))
            : Path(from: CGPoint(x: a.x, y: size.height + 60), to: CGPoint(x: a.x, y: -60))
    }

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation) { time in
                let now = max(0, time.date.timeIntervalSince(start) - Self.rest)
                ZStack {
                    Canvas { ctx, _ in sprinkle(ctx, now) }
                    FlutterbyFlutter(color: color, size: size, beats: 4)
                        .rotationEffect(.degrees((path.up ? 0 : 68) + 12 * cos(now / Self.crossing * 12)))
                        .position(place(now))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    /// Where the butterfly is, `seconds` into its flight: on the row, swaying a little.
    private func place(_ seconds: Double) -> CGPoint {
        let t = seconds / Self.crossing, sway = 9 * sin(t * 12)
        return CGPoint(x: path.from.x + (path.to.x - path.from.x) * t + (path.up ? sway : 0),
                       y: path.from.y + (path.to.y - path.from.y) * t + (path.up ? 0 : sway))
    }

    /// Each grain starts where the butterfly was, then drifts down, twinkles and fades. Its place,
    /// size and color come from its number, so every frame draws the same grains.
    private func sprinkle(_ ctx: GraphicsContext, _ now: Double) {
        let colors = [Theme.Card.honey, Theme.Card.honeyLine, color, Theme.Card.honeyInner]
        let each = Self.crossing / 340
        for k in 0..<340 {
            let born = Double(k) * each, age = now - born
            guard age > 0 else { break }
            func chance(_ n: Double) -> Double { let v = sin(Double(k) * 12.9898 + n * 78.233) * 43758.5453; return v - v.rounded(.down) }
            let life = Self.dust * (0.6 + 0.4 * chance(1))
            guard age < life else { continue }
            let from = place(born), part = age / life
            let x = from.x - (path.up ? 0 : 14) + (chance(2) - 0.5) * size * 0.55 + (chance(3) - 0.5) * 30 * part
            let y = from.y + (path.up ? 14 : 0) + (chance(4) - 0.5) * size * 0.6 + 44 * part * part
            let twinkle = 0.65 + 0.35 * sin(age * 16 + chance(5) * 6.28)
            let r = (4 + 7 * chance(6)) * (1 - 0.6 * part) * twinkle
            var star = SwiftUI.Path()
            for i in 0..<8 {
                let a = Double(i) * .pi / 4, reach = i % 2 == 0 ? r : r * 0.34
                let at = CGPoint(x: x + reach * cos(a), y: y + reach * sin(a))
                if i == 0 { star.move(to: at) } else { star.addLine(to: at) }
            }
            star.closeSubpath()
            ctx.fill(star, with: .color(colors[k % colors.count].opacity(1 - part * part)))
        }
    }
}

/// A tile on the table. It glows when pixie dust lands on it, then settles back to normal.
struct FlutterbyTableTile: View {
    let tile: FlutterbyTile
    var size: CGFloat
    var mark: FlutterbyTileView.Mark
    /// When the dust lands, or nil.
    var lights: Date?
    /// Whose tile it is, by color, when it's one of the newest.
    var ring: Color?
    @State private var glow = 0.0

    var body: some View {
        FlutterbyTileView(tile: tile, size: size, mark: mark, glow: glow, ring: ring)
            .task(id: lights) {
                guard let lights else { glow = 0; return }
                try? await Task.sleep(for: .seconds(max(0, lights.timeIntervalSinceNow)))
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.15)) { glow = 1 }
                try? await Task.sleep(for: .seconds(FlutterbyFlight.glow * 0.5))
                withAnimation(.easeInOut(duration: FlutterbyFlight.glow * 0.5)) { glow = 0 }
            }
    }
}

/// The bag of tiles: a cloth sack tied with a cord, with how many are left written on it.
struct FlutterbyBag: View {
    var count: Int
    var size: CGFloat

    var body: some View {
        Canvas { ctx, box in
            let k = box.width / 100
            ctx.scaleBy(x: k, y: k)
            let ink = GraphicsContext.Shading.color(Theme.Card.ink)
            let line = StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)
            // the gathered cloth above the cord
            var top = Path()
            top.move(to: CGPoint(x: 38, y: 25))
            top.addQuadCurve(to: CGPoint(x: 27, y: 6), control: CGPoint(x: 35, y: 14))
            top.addQuadCurve(to: CGPoint(x: 42, y: 8), control: CGPoint(x: 35, y: 11))
            top.addQuadCurve(to: CGPoint(x: 58, y: 8), control: CGPoint(x: 50, y: 2))
            top.addQuadCurve(to: CGPoint(x: 73, y: 6), control: CGPoint(x: 65, y: 11))
            top.addQuadCurve(to: CGPoint(x: 62, y: 25), control: CGPoint(x: 65, y: 14))
            top.closeSubpath()
            ctx.fill(top, with: .color(Color(hex: 0xc99f63)))
            ctx.stroke(top, with: ink, style: line)
            // the full sack
            var sack = Path()
            sack.move(to: CGPoint(x: 37, y: 25))
            sack.addCurve(to: CGPoint(x: 5, y: 72), control1: CGPoint(x: 20, y: 33), control2: CGPoint(x: 5, y: 52))
            sack.addCurve(to: CGPoint(x: 30, y: 97), control1: CGPoint(x: 5, y: 90), control2: CGPoint(x: 14, y: 97))
            sack.addLine(to: CGPoint(x: 70, y: 97))
            sack.addCurve(to: CGPoint(x: 95, y: 72), control1: CGPoint(x: 86, y: 97), control2: CGPoint(x: 95, y: 90))
            sack.addCurve(to: CGPoint(x: 63, y: 25), control1: CGPoint(x: 95, y: 52), control2: CGPoint(x: 80, y: 33))
            sack.closeSubpath()
            ctx.fill(sack, with: .linearGradient(Gradient(colors: [Color(hex: 0xf0d6a4), Color(hex: 0xdcb677)]), startPoint: CGPoint(x: 50, y: 25), endPoint: CGPoint(x: 50, y: 97)))
            // folds, falling from the cord
            var folds = Path()
            for (x, to) in [(42.0, 30.0), (58.0, 70.0)] {
                folds.move(to: CGPoint(x: x, y: 31))
                folds.addQuadCurve(to: CGPoint(x: to, y: 43), control: CGPoint(x: x, y: 38))
            }
            ctx.stroke(folds, with: .color(Theme.Card.ink.opacity(0.4)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
            ctx.stroke(sack, with: ink, style: line)
            // the cord and its two ends
            var cord = Path()
            cord.move(to: CGPoint(x: 36, y: 26))
            cord.addQuadCurve(to: CGPoint(x: 64, y: 26), control: CGPoint(x: 50, y: 31))
            cord.move(to: CGPoint(x: 63, y: 27))
            cord.addQuadCurve(to: CGPoint(x: 78, y: 27), control: CGPoint(x: 71, y: 20))
            cord.move(to: CGPoint(x: 63, y: 27))
            cord.addQuadCurve(to: CGPoint(x: 73, y: 38), control: CGPoint(x: 72, y: 29))
            ctx.stroke(cord, with: ink, style: StrokeStyle(lineWidth: 8, lineCap: .round))
            ctx.stroke(cord, with: .color(Theme.Card.dance), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        }
        .frame(width: size, height: size)
        .overlay {
            Text("\(count)").font(.system(size: size * 0.42, weight: .bold, design: .serif)).monospacedDigit().foregroundStyle(Theme.Card.ink)
                .contentTransition(.numericText(value: Double(count)))
                .fixedSize()
                .offset(y: size * 0.17)
        }
        .opacity(count == 0 ? 0.5 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count == 0 ? "The bag is empty" : "\(count) tiles in the bag")
    }
}

enum FlutterbyColors {
    static let fills: [Color] = [
        Color(hex: 0xc4262e), // red
        Color(hex: 0xf58a1f), // orange
        Color(hex: 0xf7d51d), // yellow
        Color(hex: 0x2c8a3e), // green
        Color(hex: 0x45a6e5), // blue
        Color(hex: 0x6a2c9a)  // purple
    ]
    static let names = ["red", "orange", "yellow", "green", "blue", "purple"]
    /// The players' butterflies, one for each seat.
    static let players: [Color] = [Color(hex: 0xd9a521), Color(hex: 0x6b4f8f), Color(hex: 0x2f7a52), Color(hex: 0xb5482e), Color(hex: 0x2b78b5), Color(hex: 0xd1588f)]
}

extension FlutterbyTile {
    var art: FlutterbyShape { FlutterbyShape(rawValue: shape) ?? .comb }
    var name: String { "\(FlutterbyColors.names[color]) \(art.name)" }
}

private extension View {
    @ViewBuilder func flat(_ on: Bool) -> some View { if on { compositingGroup() } else { self } }
}

/// One tile, `size` points square.
struct FlutterbyTileView: View {
    enum Mark { case none, newest, pending, selected }
    let tile: FlutterbyTile
    var size: CGFloat
    var mark: Mark = .none
    /// 0 is a plain tile, 1 is lit up by pixie dust.
    var glow = 0.0
    /// The color of the player whose marked tile it is. The newest tiles glow in it.
    var ring: Color?
    /// Only the paper, without its shape.
    var bare = false

    var body: some View {
        let corner = RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
        corner
            .fill(LinearGradient(colors: [Theme.Card.paperMid, Theme.Card.paperEdge], startPoint: .top, endPoint: .bottom))
            .overlay { if let played { corner.fill(played.opacity(0.2)) } }
            .overlay {
                corner.fill(RadialGradient(colors: [Color(hex: 0xfffbe0), Color(hex: 0xffd84a)], center: .center, startRadius: size * 0.1, endRadius: size * 0.7)).opacity(glow)
            }
            .overlay {
                if !bare { FlutterbyShapeView(shape: tile.art, color: FlutterbyColors.fills[tile.color], size: size * 0.8) }
            }
            .overlay { corner.strokeBorder(edge, lineWidth: mark == .none ? max(0.8, size * 0.02) : max(2, size * (played == nil ? 0.07 : 0.09))) }
            .frame(width: size, height: size)
            .flat(bare)   // in a picture each part would cast a shadow on the ones under it
            .shadow(color: .black.opacity(0.22), radius: size * 0.04, y: size * 0.03)
            .shadow(color: played ?? .clear, radius: size * 0.1)
            .shadow(color: played?.opacity(0.7) ?? .clear, radius: size * 0.22)
            .shadow(color: Color(hex: 0xffc31f).opacity(glow), radius: size * 0.12)
            .shadow(color: Color(hex: 0xffc31f).opacity(glow * 0.9), radius: size * 0.3)
            .scaleEffect(1 + 0.07 * glow)
            .accessibilityElement()
            .accessibilityLabel(tile.name)
    }

    private var played: Color? { mark == .newest ? ring : nil }

    private var edge: Color {
        switch mark {
        case .none: Theme.Card.rule
        case .newest: ring ?? Theme.Card.honeyLine
        case .pending, .selected: ring ?? Theme.Card.dance
        }
    }
}
