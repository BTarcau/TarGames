import SwiftUI

// Glass Points' look: Apple's Liquid Glass on iOS 26 and later, and a frosted-glass stand-in on
// older systems. Pieces lying on the board are drawn (400 live glass panes would be too slow), as
// tinted glass squares with a bevel, like the real pieces; the piece in your hand, the tray and
// the controls are real glass.

enum GlassStyle {
    /// The board: a calm, solid surface for the glass to sit on.
    static let board = Color(light: 0xf3f1ec, dark: 0x1a1f27)
    static let boardEdge = Color(light: 0xd9d4c9, dark: 0x2c3440)
    static let grid = Color(light: 0xe2ddd2, dark: 0x252c37)
    static let back = Color(light: 0xe6e9ee, dark: 0x0f1319)

    /// The wooden board: dark polished cherry (design/make-glass-wood.py), with the grid cut into it.
    static let wood = Image("WoodCherry")
    static let groove = Color.black.opacity(0.42)
    static let grooveLight = Color(red: 1, green: 0.86, blue: 0.8).opacity(0.24)
    /// The table everything sits on: pale maple (design/make-glass-wood.py).
    static let maple = Image("WoodMaple")
}

/// The whole screen's background: a maple table, dimmed in dark mode as if the lights were low.
struct GlassTable: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Color.clear
            .overlay {
                // the wood is tall, for a phone. On a screen that's wider than tall (the iPad) it
                // is laid on its side, so its grain stays fine instead of being stretched
                GeometryReader { box in
                    let sideways = box.size.width > box.size.height
                    GlassStyle.maple.resizable().interpolation(.high).scaledToFill()
                        .frame(width: sideways ? box.size.height : box.size.width, height: sideways ? box.size.width : box.size.height)
                        .rotationEffect(.degrees(sideways ? 90 : 0))
                        .frame(width: box.size.width, height: box.size.height)
                }
            }
            .overlay { if scheme == .dark { Color.black.opacity(0.62) } }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

extension View {
    /// A pane of glass behind this view, in the shape given, tinted if a color is given.
    @ViewBuilder
    func glassPane<S: Shape>(_ tint: Color? = nil, strength: Double = 0.5, in shape: S, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            let base: Glass = tint.map { Glass.regular.tint($0.opacity(strength)) } ?? .regular
            self.glassEffect(interactive ? base.interactive() : base, in: shape)
        } else {
            self.background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    if let tint { shape.fill(tint.opacity(strength * 0.8)) }
                    shape.stroke(.white.opacity(0.5), lineWidth: 0.8)
                }
            }
        }
    }

    /// A glass button style: Liquid Glass on iOS 26, a frosted capsule before it.
    @ViewBuilder
    func glassButton(prominent: Bool = false, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            if prominent { self.buttonStyle(.glassProminent).tint(tint) } else { self.buttonStyle(.glass).tint(tint) }
        } else {
            self.buttonStyle(FrostedButtonStyle(prominent: prominent, tint: tint ?? .accentColor))
        }
    }
}

private struct FrostedButtonStyle: ButtonStyle {
    var prominent: Bool
    var tint: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(prominent ? .white : TGTheme.ink)
            .background {
                ZStack {
                    Capsule().fill(.ultraThinMaterial)
                    if prominent { Capsule().fill(tint.opacity(0.85)) }
                    Capsule().stroke(.white.opacity(0.5), lineWidth: 0.8)
                }
            }
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

/// The outline of a piece: its squares joined together, scaled to fit.
struct GlassPieceShape: Shape {
    var cells: [GlassCell]

    func path(in rect: CGRect) -> Path {
        let cols = (cells.map(\.x).max() ?? 0) + 1, rows = (cells.map(\.y).max() ?? 0) + 1
        let unit = min(rect.width / CGFloat(cols), rect.height / CGFloat(rows))
        var p = Path()
        for c in cells {
            // a hair larger, so neighbouring squares join with no seam
            p.addRect(CGRect(x: rect.minX + CGFloat(c.x) * unit - 0.3, y: rect.minY + CGFloat(c.y) * unit - 0.3,
                             width: unit + 0.6, height: unit + 0.6))
        }
        return p
    }
}

/// Only the outside edge of a piece, for drawing its outline without lines between its squares.
struct GlassPieceOutline: Shape {
    var cells: [GlassCell]

    func path(in rect: CGRect) -> Path {
        let cols = (cells.map(\.x).max() ?? 0) + 1, rows = (cells.map(\.y).max() ?? 0) + 1
        let unit = min(rect.width / CGFloat(cols), rect.height / CGFloat(rows))
        let all = Set(cells)
        var p = Path()
        func line(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) {
            p.move(to: CGPoint(x: rect.minX + CGFloat(x0) * unit, y: rect.minY + CGFloat(y0) * unit))
            p.addLine(to: CGPoint(x: rect.minX + CGFloat(x1) * unit, y: rect.minY + CGFloat(y1) * unit))
        }
        for c in cells {
            if !all.contains(GlassCell(c.x, c.y - 1)) { line(c.x, c.y, c.x + 1, c.y) }
            if !all.contains(GlassCell(c.x + 1, c.y)) { line(c.x + 1, c.y, c.x + 1, c.y + 1) }
            if !all.contains(GlassCell(c.x, c.y + 1)) { line(c.x, c.y + 1, c.x + 1, c.y + 1) }
            if !all.contains(GlassCell(c.x - 1, c.y)) { line(c.x, c.y, c.x, c.y + 1) }
        }
        return p
    }
}

enum GlassDraw {
    /// Which sides of a square join another square of the same piece.
    struct Joins: OptionSet, Sendable {
        let rawValue: Int
        static let top = Joins(rawValue: 1), right = Joins(rawValue: 2), bottom = Joins(rawValue: 4), left = Joins(rawValue: 8)

        /// The sides of `c` that meet another of `cells`.
        static func of(_ c: GlassCell, in cells: Set<GlassCell>) -> Joins {
            var j: Joins = []
            if cells.contains(GlassCell(c.x, c.y - 1)) { j.insert(.top) }
            if cells.contains(GlassCell(c.x + 1, c.y)) { j.insert(.right) }
            if cells.contains(GlassCell(c.x, c.y + 1)) { j.insert(.bottom) }
            if cells.contains(GlassCell(c.x - 1, c.y)) { j.insert(.left) }
            return j
        }
    }

    /// One square of a welded glass piece. The squares of a piece run into each other with no gap:
    /// the bevel (lit along the top and left, shaded along the bottom and right) runs only around
    /// the piece's outside edge, and a faint seam marks where squares meet, as on the real pieces.
    static func square(_ ctx: inout GraphicsContext, _ r: CGRect, _ tint: Color, dark: Bool,
                       joins: Joins = [], alpha: Double = 1, lit glowing: Bool = true) {
        let bevel = max(2, r.width * 0.2)
        let round = r.width * 0.14
        let t = joins.contains(.top), rt = joins.contains(.right), b = joins.contains(.bottom), l = joins.contains(.left)
        // the body reaches right to the edge where it joins a neighbour, and is inset elsewhere
        let body = CGRect(x: r.minX + (l ? 0 : 0.5), y: r.minY + (t ? 0 : 0.5),
                          width: r.width - (l ? 0 : 0.5) - (rt ? 0 : 0.5), height: r.height - (t ? 0 : 0.5) - (b ? 0 : 0.5))
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: t || l ? 0 : round, bottomLeadingRadius: b || l ? 0 : round,
            bottomTrailingRadius: b || rt ? 0 : round, topTrailingRadius: t || rt ? 0 : round,
            style: .continuous).path(in: body)
        // fuller glass when it glows, so the colour holds up on the dark wood
        ctx.fill(shape, with: .color(tint.opacity((glowing ? 0.82 : (dark ? 0.72 : 0.62)) * alpha)))

        // the raised face: inset by the bevel on outside edges only
        let face = CGRect(x: r.minX + (l ? 0 : bevel), y: r.minY + (t ? 0 : bevel),
                          width: r.width - (l ? 0 : bevel) - (rt ? 0 : bevel),
                          height: r.height - (t ? 0 : bevel) - (b ? 0 : bevel))
        func quad(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> Path {
            var p = Path(); p.move(to: a); p.addLine(to: b); p.addLine(to: c); p.addLine(to: d); p.closeSubpath(); return p
        }
        let lit = Color.white.opacity((dark ? 0.28 : 0.42) * alpha), shade = Color.black.opacity(0.22 * alpha)
        let o = body
        if !t { ctx.fill(quad(CGPoint(x: o.minX, y: o.minY), CGPoint(x: o.maxX, y: o.minY),
                              CGPoint(x: face.maxX, y: face.minY), CGPoint(x: face.minX, y: face.minY)), with: .color(lit)) }
        if !l { ctx.fill(quad(CGPoint(x: o.minX, y: o.minY), CGPoint(x: face.minX, y: face.minY),
                              CGPoint(x: face.minX, y: face.maxY), CGPoint(x: o.minX, y: o.maxY)), with: .color(lit)) }
        if !b { ctx.fill(quad(CGPoint(x: o.minX, y: o.maxY), CGPoint(x: face.minX, y: face.maxY),
                              CGPoint(x: face.maxX, y: face.maxY), CGPoint(x: o.maxX, y: o.maxY)), with: .color(shade)) }
        if !rt { ctx.fill(quad(CGPoint(x: o.maxX, y: o.minY), CGPoint(x: o.maxX, y: o.maxY),
                               CGPoint(x: face.maxX, y: face.maxY), CGPoint(x: face.maxX, y: face.minY)), with: .color(shade)) }

        // a soft shine across the top of the face, only on squares along the piece's top edge
        if !t {
            ctx.fill(Path(face), with: .linearGradient(
                Gradient(colors: [.white.opacity(0.26 * alpha), .white.opacity(0)]),
                startPoint: CGPoint(x: face.minX, y: face.minY), endPoint: CGPoint(x: face.minX, y: face.midY + 1)))
        }

        // faint seams where squares of the piece meet
        var seam = Path()
        if rt { seam.move(to: CGPoint(x: r.maxX, y: r.minY + (t ? 0 : bevel))); seam.addLine(to: CGPoint(x: r.maxX, y: r.maxY - (b ? 0 : bevel))) }
        if b { seam.move(to: CGPoint(x: r.minX + (l ? 0 : bevel), y: r.maxY)); seam.addLine(to: CGPoint(x: r.maxX - (rt ? 0 : bevel), y: r.maxY)) }
        // (too small to see as anything but a grid in the tray, so only on the board)
        if r.width >= 16 { ctx.stroke(seam, with: .color(.black.opacity(0.08 * alpha)), lineWidth: 0.7) }

        // the outside edge, in a deeper shade of the glass
        var edge = Path()
        if !t { edge.move(to: CGPoint(x: o.minX, y: o.minY)); edge.addLine(to: CGPoint(x: o.maxX, y: o.minY)) }
        if !rt { edge.move(to: CGPoint(x: o.maxX, y: o.minY)); edge.addLine(to: CGPoint(x: o.maxX, y: o.maxY)) }
        if !b { edge.move(to: CGPoint(x: o.maxX, y: o.maxY)); edge.addLine(to: CGPoint(x: o.minX, y: o.maxY)) }
        if !l { edge.move(to: CGPoint(x: o.minX, y: o.maxY)); edge.addLine(to: CGPoint(x: o.minX, y: o.minY)) }
        ctx.stroke(edge, with: .color(tint.opacity(0.9 * alpha)), lineWidth: 0.9)
    }

    /// A soft light inside the glass, brightest in the middle of each piece and fading toward its
    /// edges, as if lit from within. One blurred layer for every square given, clipped to the
    /// glass, so it's drawn once per frame however many pieces there are. Joined sides glow right
    /// through, so a piece glows as one.
    static func glow(_ ctx: inout GraphicsContext, _ squares: [(rect: CGRect, tint: Color, joins: Joins)],
                     unit: CGFloat, dark: Bool, alpha: Double = 1) {
        guard !squares.isEmpty else { return }
        var glass = Path()
        for s in squares { glass.addRect(s.rect) }
        var c = ctx
        c.clip(to: glass)
        c.blendMode = .screen
        c.drawLayer { layer in
            layer.addFilter(.blur(radius: unit * 0.3))
            let k = unit * 0.26
            for s in squares {
                let r = s.rect, j = s.joins
                let core = CGRect(x: r.minX + (j.contains(.left) ? 0 : k), y: r.minY + (j.contains(.top) ? 0 : k),
                                  width: r.width - (j.contains(.left) ? 0 : k) - (j.contains(.right) ? 0 : k),
                                  height: r.height - (j.contains(.top) ? 0 : k) - (j.contains(.bottom) ? 0 : k))
                layer.fill(Path(core), with: .color(s.tint.opacity(alpha)))
                layer.fill(Path(core), with: .color(.white.opacity((dark ? 0.1 : 0.2) * alpha)))
                let heart = r.insetBy(dx: unit * 0.3, dy: unit * 0.3)
                layer.fill(Path(ellipseIn: heart), with: .color(.white.opacity((dark ? 0.22 : 0.36) * alpha)))
            }
        }
    }
}

/// A piece drawn as glass squares, for the tray and the results.
struct GlassPieceView: View {
    var cells: [GlassCell]
    var tint: Color
    var unit: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let cols = (cells.map(\.x).max() ?? 0) + 1, rows = (cells.map(\.y).max() ?? 0) + 1
        Canvas { ctx, _ in
            let all = Set(cells)
            let squares = cells.map { c in
                (rect: CGRect(x: CGFloat(c.x) * unit, y: CGFloat(c.y) * unit, width: unit, height: unit),
                 tint: tint, joins: GlassDraw.Joins.of(c, in: all))
            }
            for s in squares { GlassDraw.square(&ctx, s.rect, tint, dark: scheme == .dark, joins: s.joins) }
            GlassDraw.glow(&ctx, squares, unit: unit, dark: scheme == .dark)
        }
        .frame(width: CGFloat(cols) * unit, height: CGFloat(rows) * unit)
    }
}
