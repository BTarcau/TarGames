import SwiftUI

/// The board: 15, 18 or 20 squares a side for 2, 3 or 4 players. Placed pieces are drawn glass; the piece in your hand floats over the board
/// as real glass, with a green edge where it fits and a red one where it doesn't.
///
/// Tap a square to move the piece there; drag anywhere to slide it (it moves with your finger
/// without sitting under it, so you can see where it's going).
struct GlassBoardView: View {
    let model: GlassModel
    var width: CGFloat
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragFrom: (start: CGPoint, x: Int, y: Int)?

    private var squares: Int { model.game?.size ?? GlassGame.size(for: 4) }
    private var cell: CGFloat { GlassBoardMetrics.cell(width: width, squares: squares) }
    /// The wooden rim around the play area.
    private var inset: CGFloat { GlassBoardMetrics.inset(width: width) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { ctx, _ in draw(&ctx) }
                .frame(width: width, height: width)
                .accessibilityHidden(true)
            if let h = model.held, let me = model.personToMove {
                held(h, tint: model.tint(me))
            }
        }
        .frame(width: width, height: width)
        .background { wood }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(
            LinearGradient(colors: [.white.opacity(0.22), .black.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing),
            lineWidth: 1))
        .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.boardFrame = $0 }
        .contentShape(Rectangle())
        // sliding a piece on the board doesn't scroll the page; the rest of the page still scrolls
        .highPriorityGesture(model.held == nil ? nil : drag)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Board")
        .accessibilityValue(summary)
    }

    // MARK: Drawing

    /// Polished cherry, with a soft sheen across it like varnish catching the light.
    private var wood: some View {
        ZStack {
            GlassStyle.wood.resizable().interpolation(.high).scaledToFill()
            LinearGradient(stops: [.init(color: .white.opacity(0.14), location: 0), .init(color: .white.opacity(0), location: 0.45),
                                   .init(color: .black.opacity(scheme == .dark ? 0.35 : 0.2), location: 1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .frame(width: width, height: width)
        .clipped()
    }

    private func rect(_ x: Int, _ y: Int) -> CGRect {
        CGRect(x: inset + CGFloat(x) * cell, y: inset + CGFloat(y) * cell, width: cell, height: cell)
    }

    private func draw(_ ctx: inout GraphicsContext) {
        guard let game = model.game else { return }
        let dark = scheme == .dark
        let n = game.size
        // the play area, sunk a little into the wood: shadow along its top and left inside edge
        let span = CGFloat(n) * cell
        let area = CGRect(x: inset, y: inset, width: span, height: span)
        ctx.fill(Path(area), with: .color(.black.opacity(0.12)))
        let lip = max(3, cell * 0.25)
        ctx.fill(Path(CGRect(x: area.minX, y: area.minY, width: span, height: lip)), with: .linearGradient(
            Gradient(colors: [.black.opacity(0.4), .black.opacity(0)]),
            startPoint: CGPoint(x: 0, y: area.minY), endPoint: CGPoint(x: 0, y: area.minY + lip)))
        ctx.fill(Path(CGRect(x: area.minX, y: area.minY, width: lip, height: span)), with: .linearGradient(
            Gradient(colors: [.black.opacity(0.4), .black.opacity(0)]),
            startPoint: CGPoint(x: area.minX, y: 0), endPoint: CGPoint(x: area.minX + lip, y: 0)))

        // the grid, cut into the wood: a dark groove with a faint lit edge below and right of it
        var grid = Path()
        for i in 0...n {
            let v = inset + CGFloat(i) * cell
            grid.move(to: CGPoint(x: inset, y: v)); grid.addLine(to: CGPoint(x: inset + span, y: v))
            grid.move(to: CGPoint(x: v, y: inset)); grid.addLine(to: CGPoint(x: v, y: inset + span))
        }
        ctx.stroke(grid.offsetBy(dx: 0.8, dy: 0.8), with: .color(GlassStyle.grooveLight), lineWidth: 1)
        ctx.stroke(grid, with: .color(GlassStyle.groove), lineWidth: 1)
        ctx.stroke(Path(area), with: .color(.white.opacity(0.1)), lineWidth: 1)

        // home corners not yet taken: a soft wash of the player's color
        for p in 0..<game.players where game.isFirstMove(p) {
            let c = game.corner(of: p)
            let r = rect(c.x, c.y).insetBy(dx: 2, dy: 2)
            ctx.fill(Path(roundedRect: r, cornerRadius: 3), with: .color(model.tint(p).opacity(0.25)))
            ctx.stroke(Path(roundedRect: r, cornerRadius: 3), with: .color(model.tint(p).opacity(0.7)),
                       style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2]))
        }

        // the pieces
        var lit: [(rect: CGRect, tint: Color, joins: GlassDraw.Joins)] = []
        for y in 0..<n {
            for x in 0..<n {
                let o = game.owner(x, y)
                // the losers' glass is breaking (drawn by GlassShatterLayer) or already gone
                guard o >= 0, model.shatter?.losers.contains(o) != true else { continue }
                // a player's squares only meet side to side within one piece, so a neighbour of
                // the same color is the same piece: weld them together
                var joins: GlassDraw.Joins = []
                if game.owner(x, y - 1) == o { joins.insert(.top) }
                if game.owner(x + 1, y) == o { joins.insert(.right) }
                if game.owner(x, y + 1) == o { joins.insert(.bottom) }
                if game.owner(x - 1, y) == o { joins.insert(.left) }
                GlassDraw.square(&ctx, rect(x, y), model.tint(o), dark: dark, joins: joins)
                lit.append((rect(x, y), model.tint(o), joins))
            }
        }
        GlassDraw.glow(&ctx, lit, unit: cell, dark: dark)

        // the last piece placed gets a bright edge
        if let last = model.lastMove, model.shatter?.losers.contains(last.player) != true {
            let cells = Set(last.move.cells)
            var outline = Path()
            for c in cells {
                let r = rect(c.x, c.y)
                if !cells.contains(GlassCell(c.x, c.y - 1)) { outline.move(to: CGPoint(x: r.minX, y: r.minY)); outline.addLine(to: CGPoint(x: r.maxX, y: r.minY)) }
                if !cells.contains(GlassCell(c.x + 1, c.y)) { outline.move(to: CGPoint(x: r.maxX, y: r.minY)); outline.addLine(to: CGPoint(x: r.maxX, y: r.maxY)) }
                if !cells.contains(GlassCell(c.x, c.y + 1)) { outline.move(to: CGPoint(x: r.minX, y: r.maxY)); outline.addLine(to: CGPoint(x: r.maxX, y: r.maxY)) }
                if !cells.contains(GlassCell(c.x - 1, c.y)) { outline.move(to: CGPoint(x: r.minX, y: r.minY)); outline.addLine(to: CGPoint(x: r.minX, y: r.maxY)) }
            }
            ctx.stroke(outline, with: .color(.white.opacity(dark ? 0.8 : 0.95)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        }

        // where the person whose turn it is can grow from
        if let me = model.personToMove {
            for a in game.anchors(for: me) {
                let r = rect(a.x, a.y)
                // a small lit bead of the player's glass, bright enough to see on the dark wood
                let d = max(5, cell * 0.32)
                let bead = CGRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)
                ctx.fill(Path(ellipseIn: bead.insetBy(dx: -d * 0.35, dy: -d * 0.35)), with: .radialGradient(
                    Gradient(colors: [model.tint(me).opacity(0.55), model.tint(me).opacity(0)]),
                    center: CGPoint(x: r.midX, y: r.midY), startRadius: 0, endRadius: d * 0.85))
                ctx.fill(Path(ellipseIn: bead), with: .color(model.tint(me)))
                ctx.fill(Path(ellipseIn: bead.insetBy(dx: d * 0.3, dy: d * 0.3)), with: .color(.white.opacity(0.75)))
            }
        }
    }

    // MARK: The piece in hand

    private func held(_ h: GlassModel.Held, tint: Color) -> some View {
        let shape = h.shape
        let cols = (shape.map(\.x).max() ?? 0) + 1, rows = (shape.map(\.y).max() ?? 0) + 1
        let fits = model.heldFits
        let edge = fits ? TGTheme.good : TGTheme.bad
        return ZStack(alignment: .topLeading) {
            GlassPieceView(cells: shape, tint: tint, unit: cell)
                .opacity(0.55)
            GlassPieceOutline(cells: shape)
                .stroke(edge, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        .frame(width: CGFloat(cols) * cell, height: CGFloat(rows) * cell, alignment: .topLeading)
        .glassPane(tint, strength: 0.35, in: GlassPieceShape(cells: shape))
        .shadow(color: .black.opacity(0.25), radius: 6, y: 4)
        .scaleEffect(dragFrom == nil || reduceMotion ? 1 : 1.06, anchor: .center)
        .offset(x: inset + CGFloat(h.x) * cell, y: inset + CGFloat(h.y) * cell)
        .animation(reduceMotion ? nil : .spring(duration: 0.18), value: h)
        .allowsHitTesting(false)
    }

    // MARK: Moving it

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { v in
                guard let h = model.held else { return }
                if dragFrom == nil { dragFrom = (v.startLocation, h.x, h.y) }
                guard let from = dragFrom else { return }
                let dx = Int(((v.location.x - from.start.x) / cell).rounded())
                let dy = Int(((v.location.y - from.start.y) / cell).rounded())
                if abs(v.translation.width) > 6 || abs(v.translation.height) > 6 {
                    model.moveHeld(x: from.x + dx, y: from.y + dy)
                }
            }
            .onEnded { v in
                defer { dragFrom = nil }
                // a tap moves the piece to the square tapped
                if abs(v.translation.width) <= 6 && abs(v.translation.height) <= 6 {
                    let x = Int((v.location.x - inset) / cell), y = Int((v.location.y - inset) / cell)
                    if (0..<squares).contains(x), (0..<squares).contains(y) {
                        model.moveHeld(fitting: GlassCell(x, y))
                    }
                }
            }
    }

    private var summary: String {
        guard let game = model.game else { return "" }
        return (0..<game.players).map { p in
            let placed = GlassPiece.all.count - game.piecesLeft(p)
            return "\(model.name(p)): \(placed) pieces placed"
        }.joined(separator: ". ")
    }
}
