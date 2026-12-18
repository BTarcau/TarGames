import SwiftUI

// Drawing Brick Smash's field in a Canvas, in field units (560 × 330): bricks, break animations,
// particles, power-up capsules, the paddle and balls with their trails. The How to play page uses
// the same brick and ball drawing.

enum SmashDraw {
    static let bg = Color(hex: 0x0B1026)
    static let bgTop = Color(hex: 0x182356)
    static let bgBottom = Color(hex: 0x0E1230)

    /// The eight brick colors: red, orange, yellow, green, cyan, blue, purple, pink.
    static let palette: [UInt32] = [0xF0444B, 0xF7862A, 0xF8C933, 0x35C46A, 0x22C3D9, 0x4A7CF2, 0xA35CF0, 0xF25AA8]

    static func color(_ hex: UInt32, _ opacity: Double = 1) -> Color { Color(hex: hex).opacity(opacity) }

    /// A brick's main color.
    static func base(_ b: SmashBrick) -> UInt32 {
        switch b.kind {
        case .plain, .mover, .cage: palette[b.color % 8]
        case .tough: 0x8FA3CC
        case .hard: 0x6578A6
        case .steel: 0x8B95A1
        case .tnt: 0xD8282F
        case .glass: 0xDDEBFF
        case .gift: 0xF6B82C
        case .regrow: 0x34D399
        case .portal: b.color == 0 ? 0x8B5CF6 : 0x22D3EE
        case .key: 0xFFD34D
        case .lock: b.locked ? 0x4A5262 : 0xFFD34D
        case .ghost: 0xB9A6FF
        case .bumper: 0xFF5FA2
        }
    }

    /// The color of a particle code (0…7 brick colors, then the engine's special ones).
    static func bitColor(_ code: Int) -> UInt32 {
        switch code {
        case SmashEngine.pollenColor: 0xFFD93B
        case SmashEngine.emberColor: 0xFF8A1F
        case SmashEngine.petalColor: 0xFF9BC8
        case SmashEngine.sparkColor: 0xFFF6C2
        case SmashEngine.dustColor: 0x9AA3B8
        case SmashEngine.shardColor: 0xFFB8F7
        default: palette[((code % 8) + 8) % 8]
        }
    }

    // MARK: The whole field

    static func field(_ ctx: inout GraphicsContext, _ e: SmashEngine, clock: Double) {
        let W = SmashField.width, H = SmashField.height
        let frame = CGRect(x: 0, y: 0, width: W, height: H)
        ctx.fill(Path(roundedRect: frame, cornerRadius: 10),
                 with: .linearGradient(Gradient(colors: [bgTop, bgBottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: H)))
        // faint dots, so the field has some depth
        var dots = Path()
        for x in stride(from: 20.0, to: W, by: 40) {
            for y in stride(from: 20.0, to: H, by: 40) { dots.addEllipse(in: CGRect(x: x - 0.8, y: y - 0.8, width: 1.6, height: 1.6)) }
        }
        ctx.fill(dots, with: .color(.white.opacity(0.06)))

        // regrowers waiting to come back
        for b in e.bricks where !b.alive && b.regrowAt != nil {
            let r = CGRect(x: b.x + 2, y: b.y + 2, width: b.w - 4, height: b.h - 4)
            ctx.stroke(Path(roundedRect: r, cornerRadius: 3), with: .color(color(0x34D399, 0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        }
        for b in e.bricks where b.alive { brick(&ctx, b, clock: clock) }
        for f in e.fades { fade(&ctx, f) }

        for s in e.shots {
            ctx.fill(Path(roundedRect: CGRect(x: s.x - 1, y: s.y - 7, width: 2, height: 9), cornerRadius: 1), with: .color(color(0xFFE066)))
        }
        for p in e.pellets {
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)), with: .color(color(0xFFB347, 0.3)))
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2, y: p.y - 2, width: 4, height: 4)), with: .color(color(0xFFE9B0)))
        }
        for r in e.rocketsFlying { rocket(&ctx, x: r.x, y: r.y, scale: 1, flame: r.age) }
        for bit in e.bits {
            let a = max(0, bit.life / bit.maxLife)
            let r = CGRect(x: bit.x - bit.size / 2, y: bit.y - bit.size / 2, width: bit.size, height: bit.size)
            let c = color(bitColor(bit.color), a)
            switch bit.color {
            case SmashEngine.pollenColor, SmashEngine.emberColor, SmashEngine.sparkColor, SmashEngine.dustColor:
                ctx.fill(Path(ellipseIn: r), with: .color(c))
            case SmashEngine.petalColor:
                var l = ctx
                l.translateBy(x: bit.x, y: bit.y)
                l.rotate(by: .radians(bit.spin * bit.life))
                l.fill(Path(ellipseIn: CGRect(x: -bit.size, y: -bit.size / 2.4, width: bit.size * 2, height: bit.size / 1.2)), with: .color(c))
            case SmashEngine.shardColor:
                var l = ctx
                l.translateBy(x: bit.x, y: bit.y)
                l.rotate(by: .radians(bit.spin * bit.life))
                var tri = Path()
                tri.move(to: CGPoint(x: 0, y: -bit.size))
                tri.addLine(to: CGPoint(x: bit.size * 0.7, y: bit.size * 0.6))
                tri.addLine(to: CGPoint(x: -bit.size * 0.7, y: bit.size * 0.4))
                tri.closeSubpath()
                l.fill(tri, with: .color(c))
            default:
                ctx.fill(Path(r), with: .color(c))
            }
        }
        for d in e.drops { capsule(&ctx, d, clock: clock) }

        if e.netOn {
            let y = SmashField.netY
            ctx.stroke(Path { $0.move(to: CGPoint(x: 4, y: y)); $0.addLine(to: CGPoint(x: W - 4, y: y)) },
                       with: .color(color(0x5EEAD4, 0.35)), lineWidth: 5)
            ctx.stroke(Path { $0.move(to: CGPoint(x: 4, y: y)); $0.addLine(to: CGPoint(x: W - 4, y: y)) },
                       with: .color(color(0x5EEAD4)), lineWidth: 1.5)
        }
        paddle(&ctx, e)

        let look = e.ballKind.look
        for b in e.balls { trail(&ctx, b, look: look, r: e.ballR) }
        let loopPulse = e.canTap
        for b in e.balls {
            ball(&ctx, x: b.x, y: b.y, r: e.ballR, look: look, tumble: b.tumble, spin: b.spin, spinAngle: b.spinAngle)
            if loopPulse && b.armed {
                let p = 0.5 + 0.5 * sin(clock * 12)
                ctx.stroke(Path(ellipseIn: CGRect(x: b.x - 10 - 3 * p, y: b.y - 10 - 3 * p, width: 20 + 6 * p, height: 20 + 6 * p)),
                           with: .color(color(0xFFD93B, 0.8)), lineWidth: 1.2)
            }
        }
        for c in e.callouts { callout(&ctx, c) }
        timers(&ctx, e.timers, clock: clock)
    }

    // MARK: Power-up timers and callouts

    /// The color of a capsule, chip or timer bar.
    static func tint(_ item: SmashPickup) -> UInt32 {
        switch item {
        case .ball: item.kind?.look.glow ?? 0xFFD93B
        case .power(let p): p.good ? 0x3B82F6 : 0xE5484D
        case .mystery: 0x8B5CF6
        case .bonus(let n): n >= 500 ? 0xFF7AC8 : n >= 250 ? 0xF6C344 : n >= 100 ? 0xC9D3E0 : 0xD08C57
        }
    }

    /// A bar along the top of the field for each running power-up, shrinking as it runs out
    /// (blinking in its last 3 s). One that lasts until something happens stays full.
    static func timers(_ ctx: inout GraphicsContext, _ list: [SmashEngine.Timer], clock: Double) {
        guard !list.isEmpty else { return }
        let barW = 78.0, barH = 5.0, icon = 9.0, gap = 18.0
        let one = icon + 4 + barW
        var x = (SmashField.width - (Double(list.count) * one + Double(list.count - 1) * gap)) / 2
        let y = 11.0
        for t in list {
            let c = tint(t.item)
            var symbol = ctx.resolve(Image(systemName: t.item.symbol))
            symbol.shading = .color(color(c))
            ctx.draw(symbol, in: CGRect(x: x, y: y - icon / 2, width: icon, height: icon))
            let track = CGRect(x: x + icon + 4, y: y - barH / 2, width: barW, height: barH)
            ctx.fill(Path(roundedRect: track, cornerRadius: barH / 2), with: .color(.white.opacity(0.12)))
            let share = max(0, min(1, t.left ?? 1))
            let blink = (t.seconds ?? 99) < 3 && sin(clock * 16) < 0
            if share > 0 {
                let fill = CGRect(x: track.minX, y: track.minY, width: max(barH, barW * share), height: barH)
                ctx.fill(Path(roundedRect: fill, cornerRadius: barH / 2), with: .color(color(c, blink ? 0.35 : 0.95)))
            }
            if t.left == nil {
                // lasts until something happens: full, with a slow shine running along it
                let p = (clock * 0.6).truncatingRemainder(dividingBy: 1)
                var l = ctx
                l.clip(to: Path(roundedRect: track, cornerRadius: barH / 2))
                l.fill(Path(CGRect(x: track.minX - 14 + (barW + 28) * p, y: track.minY, width: 14, height: barH)),
                       with: .linearGradient(Gradient(colors: [.white.opacity(0), .white.opacity(0.6), .white.opacity(0)]),
                                             startPoint: CGPoint(x: track.minX - 14 + (barW + 28) * p, y: 0),
                                             endPoint: CGPoint(x: track.minX + (barW + 28) * p, y: 0)))
            }
            x += one + gap
        }
    }

    /// "+250" or "? Lasers", rising from the paddle and fading.
    static func callout(_ ctx: inout GraphicsContext, _ c: SmashEngine.Callout) {
        let t = c.age / SmashEngine.Callout.life
        let a = t < 0.15 ? t / 0.15 : t > 0.6 ? max(0, 1 - (t - 0.6) / 0.4) : 1
        let s = 1 + 0.25 * max(0, 1 - t / 0.15)
        let text = Text(c.text).font(.system(size: 11 * s, weight: .heavy, design: .rounded))
        ctx.draw(text.foregroundColor(.black.opacity(0.5 * a)), at: CGPoint(x: c.x + 0.8, y: c.y + 0.8))
        ctx.draw(text.foregroundColor(color(c.color, a)), at: CGPoint(x: c.x, y: c.y))
    }

    // MARK: Bricks

    static func brick(_ ctx: inout GraphicsContext, _ b: SmashBrick, clock: Double) {
        let rect = CGRect(x: b.x + 1, y: b.y + 1, width: b.w - 2, height: b.h - 2)
        let main = base(b)
        switch b.kind {
        case .bumper:
            let c = CGRect(x: b.cx - b.bumperR, y: b.cy - b.bumperR, width: b.bumperR * 2, height: b.bumperR * 2)
            ctx.fill(Path(ellipseIn: c), with: .radialGradient(Gradient(colors: [color(0xFFC2DD), color(main)]),
                                                                center: CGPoint(x: b.cx - 2, y: b.cy - 2), startRadius: 0, endRadius: b.bumperR))
            ctx.stroke(Path(ellipseIn: c.insetBy(dx: 1, dy: 1)), with: .color(.white.opacity(0.8)), lineWidth: 1.2)
            flash(&ctx, Path(ellipseIn: c), b)
            return
        case .portal:
            let c = rect.insetBy(dx: 4, dy: -1)
            ctx.fill(Path(ellipseIn: c), with: .color(color(main, 0.25)))
            var l = ctx
            l.translateBy(x: b.cx, y: b.cy)
            l.scaleBy(x: 1, y: 0.5)
            l.rotate(by: .radians(clock * 3 * (b.color == 0 ? 1 : -1)))
            l.stroke(Path(ellipseIn: CGRect(x: -12, y: -12, width: 24, height: 24)), with: .color(color(main)),
                     style: StrokeStyle(lineWidth: 2.5, dash: [5, 3]))
            return
        case .ghost where !b.revealed:
            // nearly invisible: a faint shimmer that moves along the row
            let a = 0.05 + 0.04 * sin(clock * 2 + Double(b.col))
            ctx.stroke(Path(roundedRect: rect, cornerRadius: 3), with: .color(.white.opacity(a)), lineWidth: 0.8)
            return
        default:
            break
        }

        let shape = Path(roundedRect: rect, cornerRadius: 3)
        let opacity: Double = b.kind == .glass ? 0.28 : b.kind == .ghost ? 0.6 : 1
        ctx.fill(shape, with: .linearGradient(Gradient(colors: [color(lighter(main), opacity), color(main, opacity), color(darker(main), opacity)]),
                                              startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
        // the shine along the top
        ctx.fill(Path(roundedRect: CGRect(x: rect.minX + 2, y: rect.minY + 1, width: rect.width - 4, height: 2.5), cornerRadius: 1.2),
                 with: .color(.white.opacity(b.kind == .glass ? 0.6 : 0.28)))

        let cx = b.cx, cy = b.cy
        switch b.kind {
        case .tough, .hard:
            // a dot for each hit left, and cracks once it's been hit
            let left = max(1, b.hits)
            for k in 0..<left {
                let x = cx + (Double(k) - Double(left - 1) / 2) * 6
                ctx.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: cy - 1.5, width: 3, height: 3)), with: .color(.white.opacity(0.8)))
            }
            if b.hits < b.kind.hits {
                var crack = Path()
                crack.move(to: CGPoint(x: rect.minX + 5, y: rect.minY + 2))
                crack.addLine(to: CGPoint(x: rect.minX + 9, y: cy))
                crack.addLine(to: CGPoint(x: rect.minX + 7, y: rect.maxY - 2))
                if b.hits < b.kind.hits - 1 {
                    crack.move(to: CGPoint(x: rect.maxX - 6, y: rect.minY + 2))
                    crack.addLine(to: CGPoint(x: rect.maxX - 10, y: cy + 1))
                }
                ctx.stroke(crack, with: .color(.black.opacity(0.45)), lineWidth: 0.9)
            }
        case .steel:
            for x in [rect.minX + 3.5, rect.maxX - 3.5] {
                ctx.fill(Path(ellipseIn: CGRect(x: x - 1.2, y: cy - 1.2, width: 2.4, height: 2.4)), with: .color(.white.opacity(0.55)))
            }
        case .tnt:
            for k in 0..<4 {
                var stripe = Path()
                let x = rect.minX + 4 + Double(k) * 7
                stripe.move(to: CGPoint(x: x, y: rect.maxY))
                stripe.addLine(to: CGPoint(x: x + 4, y: rect.minY))
                ctx.stroke(stripe, with: .color(.black.opacity(0.35)), lineWidth: 2)
            }
            let spark = 0.6 + 0.4 * sin(clock * 14 + Double(b.col))
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 2, y: rect.minY - 1, width: 4, height: 4)), with: .color(color(0xFFE066, spark)))
        case .glass:
            var shine = Path()
            shine.move(to: CGPoint(x: rect.minX + 6, y: rect.maxY - 1))
            shine.addLine(to: CGPoint(x: rect.minX + 11, y: rect.minY + 1))
            ctx.stroke(shine, with: .color(.white.opacity(0.7)), lineWidth: 1.2)
            ctx.stroke(shape, with: .color(.white.opacity(0.55)), lineWidth: 0.8)
        case .gift:
            star(&ctx, cx: cx, cy: cy, r: 4.5, fill: .white.opacity(0.95))
        case .mover:
            for side in [-1.0, 1.0] {
                var arrow = Path()
                let x = cx + side * 9
                arrow.move(to: CGPoint(x: x, y: cy - 3))
                arrow.addLine(to: CGPoint(x: x + side * 3, y: cy))
                arrow.addLine(to: CGPoint(x: x, y: cy + 3))
                ctx.stroke(arrow, with: .color(.white.opacity(0.75)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
            }
        case .regrow:
            var leaf = Path()
            leaf.move(to: CGPoint(x: cx - 5, y: cy + 3))
            leaf.addQuadCurve(to: CGPoint(x: cx + 5, y: cy - 3), control: CGPoint(x: cx - 4, y: cy - 5))
            leaf.addQuadCurve(to: CGPoint(x: cx - 5, y: cy + 3), control: CGPoint(x: cx + 4, y: cy + 5))
            ctx.fill(leaf, with: .color(.white.opacity(0.85)))
        case .key:
            ctx.stroke(Path(ellipseIn: CGRect(x: cx - 8, y: cy - 3, width: 6, height: 6)), with: .color(color(0x6B4A00)), lineWidth: 1.4)
            var bar = Path()
            bar.move(to: CGPoint(x: cx - 2, y: cy))
            bar.addLine(to: CGPoint(x: cx + 8, y: cy))
            bar.move(to: CGPoint(x: cx + 5, y: cy))
            bar.addLine(to: CGPoint(x: cx + 5, y: cy + 3))
            bar.move(to: CGPoint(x: cx + 8, y: cy))
            bar.addLine(to: CGPoint(x: cx + 8, y: cy + 3))
            ctx.stroke(bar, with: .color(color(0x6B4A00)), lineWidth: 1.4)
        case .lock where b.locked:
            ctx.fill(Path(roundedRect: CGRect(x: cx - 4, y: cy - 1, width: 8, height: 5.5), cornerRadius: 1), with: .color(color(0xFFD34D)))
            var hoop = Path()
            hoop.addArc(center: CGPoint(x: cx, y: cy - 1), radius: 2.6, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            ctx.stroke(hoop, with: .color(color(0xFFD34D)), lineWidth: 1.3)
        case .cage:
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 3, y: cy - 3, width: 6, height: 6)), with: .color(.white))
            var bars = Path()
            for x in [cx - 6, cx - 2, cx + 2, cx + 6] {
                bars.move(to: CGPoint(x: x, y: rect.minY + 1.5))
                bars.addLine(to: CGPoint(x: x, y: rect.maxY - 1.5))
            }
            ctx.stroke(bars, with: .color(.black.opacity(0.35)), lineWidth: 1)
        default:
            break
        }
        flash(&ctx, shape, b)
    }

    private static func flash(_ ctx: inout GraphicsContext, _ shape: Path, _ b: SmashBrick) {
        if b.flash > 0 { ctx.fill(shape, with: .color(.white.opacity(min(0.75, b.flash * 4)))) }
    }

    static func star(_ ctx: inout GraphicsContext, cx: Double, cy: Double, r: Double, fill: Color) {
        var p = Path()
        for k in 0..<10 {
            let a = Double(k) * .pi / 5 - .pi / 2
            let rr = k % 2 == 0 ? r : r * 0.45
            let pt = CGPoint(x: cx + cos(a) * rr, y: cy + sin(a) * rr)
            if k == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        ctx.fill(p, with: .color(fill))
    }

    // MARK: Break animations

    static func fade(_ ctx: inout GraphicsContext, _ f: SmashEngine.Fade) {
        let b = f.brick, t = f.t, main = base(b)
        let rect = CGRect(x: b.x + 1, y: b.y + 1, width: b.w - 2, height: b.h - 2)
        var l = ctx
        l.opacity = 1 - t
        switch f.style {
        case .crumble:
            // shrinks into itself
            let s = 1 - 0.6 * t
            l.fill(Path(roundedRect: scaled(rect, sx: s, sy: s, dy: 3 * t), cornerRadius: 3), with: .color(color(main)))
        case .burn:
            // glows orange, chars black, and curls away upward
            let r = scaled(rect, sx: 1 - 0.2 * t, sy: 1 - 0.7 * t, dy: -4 * t)
            l.fill(Path(roundedRect: r, cornerRadius: 3), with: .color(color(t < 0.4 ? 0xFF9A2E : 0x3A1A0A)))
            l.stroke(Path(roundedRect: r, cornerRadius: 3), with: .color(color(0xFFD27A, 1 - t)), lineWidth: 1.5)
        case .shatter:
            // four pieces fly on along the ball's path, spinning apart
            let halfW = rect.width / 2, halfH = rect.height / 2
            for (k, piece) in [(-1.0, -1.0), (1.0, -1.0), (-1.0, 1.0), (1.0, 1.0)].enumerated() {
                var p = l
                let push = 36 * t
                p.translateBy(x: b.cx + piece.0 * halfW / 2 + f.dx * push + piece.0 * 10 * t,
                              y: b.cy + piece.1 * halfH / 2 + f.dy * push + piece.1 * 6 * t)
                p.rotate(by: .radians((Double(k) - 1.5) * 3 * t))
                p.fill(Path(CGRect(x: -halfW / 2, y: -halfH / 2, width: halfW, height: halfH)), with: .color(color(main)))
                p.stroke(Path(CGRect(x: -halfW / 2, y: -halfH / 2, width: halfW, height: halfH)), with: .color(color(0xFF7AF5)), lineWidth: 0.8)
            }
        case .pop:
            // swells, then pops with a ring
            let s = 1 + 0.45 * t
            l.fill(Path(roundedRect: scaled(rect, sx: s, sy: s), cornerRadius: 4), with: .color(color(main)))
            let ring = 8 + 30 * t
            l.stroke(Path(ellipseIn: CGRect(x: b.cx - ring, y: b.cy - ring, width: ring * 2, height: ring * 2)),
                     with: .color(color(0x7DF9E0)), lineWidth: 2 * (1 - t) + 0.5)
        case .bloom:
            // turns into a five-petal flower that opens and fades
            let r = 3 + 9 * t
            for k in 0..<5 {
                var p = l
                p.translateBy(x: b.cx, y: b.cy)
                p.rotate(by: .radians(Double(k) * 2 * .pi / 5 + t))
                p.fill(Path(ellipseIn: CGRect(x: -r * 0.35, y: -r * 1.4, width: r * 0.7, height: r * 1.2)), with: .color(color(0xFF9BC8)))
            }
            l.fill(Path(ellipseIn: CGRect(x: b.cx - 3, y: b.cy - 3, width: 6, height: 6)), with: .color(color(0xFFD93B)))
        case .crush:
            // squashed flat from above
            let r = scaled(rect, sx: 1 + 0.25 * t, sy: max(0.08, 1 - t), dy: rect.height / 2 * t)
            l.fill(Path(roundedRect: r, cornerRadius: 2), with: .color(color(darker(main))))
        case .blast:
            let s = 1 + 0.7 * t
            l.fill(Path(roundedRect: scaled(rect, sx: s, sy: s), cornerRadius: 4), with: .color(.white))
            l.fill(Path(roundedRect: scaled(rect, sx: s * 0.8, sy: s * 0.8), cornerRadius: 3), with: .color(color(0xFFB13B, 1 - t)))
        case .zap:
            // cut in two, halves sliding apart with a glowing seam
            let gap = 8 * t
            l.fill(Path(CGRect(x: rect.minX - gap, y: rect.minY, width: rect.width / 2, height: rect.height)), with: .color(color(main)))
            l.fill(Path(CGRect(x: rect.midX + gap, y: rect.minY, width: rect.width / 2, height: rect.height)), with: .color(color(main)))
            l.fill(Path(CGRect(x: rect.midX - 1, y: rect.minY - 2, width: 2, height: rect.height + 4)), with: .color(color(0xFFF6C2)))
        }
    }

    private static func scaled(_ r: CGRect, sx: Double, sy: Double, dy: Double = 0) -> CGRect {
        CGRect(x: r.midX - r.width * sx / 2, y: r.midY - r.height * sy / 2 + dy, width: r.width * sx, height: r.height * sy)
    }

    // MARK: Paddle, capsules, balls

    static func paddle(_ ctx: inout GraphicsContext, _ e: SmashEngine) {
        let r = CGRect(x: e.paddleX - e.paddleW / 2, y: SmashField.paddleY, width: e.paddleW, height: SmashField.paddleH)
        let sticky = e.active(.sticky), rubber = e.active(.rubber), magnet = e.active(.magnet)
        let top: UInt32 = rubber ? 0xF0575E : sticky ? 0xC6F7D0 : magnet ? 0xE3E8F0 : 0xEEF2FF
        let bottom: UInt32 = rubber ? 0x8E1820 : sticky ? 0x34C46A : magnet ? 0x6B7486 : 0x7F96F5
        ctx.fill(Path(roundedRect: r.insetBy(dx: -2, dy: -2), cornerRadius: 6), with: .color(color(bottom, 0.25)))
        ctx.fill(Path(roundedRect: r, cornerRadius: 4),
                 with: .linearGradient(Gradient(colors: [color(top), color(bottom)]), startPoint: CGPoint(x: 0, y: r.minY), endPoint: CGPoint(x: 0, y: r.maxY)))
        if rubber {
            // pimpled rubber, like a ping-pong bat
            var pips = Path()
            for x in stride(from: r.minX + 5, to: r.maxX - 3, by: 5) {
                for y in [r.minY + 2.5, r.maxY - 2.5] { pips.addEllipse(in: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)) }
            }
            ctx.fill(pips, with: .color(.black.opacity(0.3)))
        }
        if e.active(.laser) {
            for x in [r.minX + 3, r.maxX - 7] {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: r.minY - 4, width: 4, height: 6), cornerRadius: 1), with: .color(color(0xFF5A5A)))
            }
        }
        if e.active(.magnet) {
            // red and silver magnet ends, with a faint pull field above
            let pulse = 0.5 + 0.5 * sin(CACurrentMediaTime() * 5)
            for (k, x) in [r.minX - 3, r.maxX - 5].enumerated() {
                let end = CGRect(x: x, y: r.minY - 1, width: 8, height: r.height + 2)
                ctx.fill(Path(roundedRect: end, cornerRadius: 2), with: .color(color(k == 0 ? 0xE5484D : 0x3B82F6)))
                ctx.fill(Path(CGRect(x: end.minX, y: end.minY, width: end.width, height: 2.5)), with: .color(color(0xE3E8F0)))
            }
            for k in 1...3 {
                let w = r.width * (0.45 + 0.25 * Double(k)), h = 6 * Double(k) + 4 * pulse
                ctx.stroke(Path(ellipseIn: CGRect(x: r.midX - w / 2, y: r.minY - h, width: w, height: h * 2)),
                           with: .color(color(0x9BD1FF, 0.16 / Double(k))), lineWidth: 1)
            }
        }
        if e.active(.cannon) {
            // a small gun on each end, barrel pointing up
            for x in [r.minX - 3, r.maxX + 3] {
                ctx.fill(Path(roundedRect: CGRect(x: x - 4, y: r.minY, width: 8, height: r.height), cornerRadius: 2), with: .color(color(0x5B6475)))
                ctx.fill(Path(roundedRect: CGRect(x: x - 1.8, y: r.minY - 6, width: 3.6, height: 7), cornerRadius: 1), with: .color(color(0x9AA3B8)))
                ctx.fill(Path(CGRect(x: x - 2.4, y: r.minY - 6.5, width: 4.8, height: 1.6)), with: .color(color(0x2B303B)))
            }
        }
        if e.rockets > 0 {
            // a rocket ready in the middle, and a launch rail
            ctx.fill(Path(roundedRect: CGRect(x: r.midX - 6, y: r.minY + 1, width: 12, height: 3), cornerRadius: 1.5), with: .color(color(0x2B303B, 0.6)))
            rocket(&ctx, x: r.midX, y: r.minY - 5, scale: 0.8, flame: nil)
        }
    }

    /// A little rocket pointing up, nose at (x, y - 7·scale); `flame` (its age) lights the exhaust.
    static func rocket(_ ctx: inout GraphicsContext, x: Double, y: Double, scale s: Double, flame: Double?) {
        if let age = flame {
            let f = 5 + 2 * sin(age * 50)
            var fire = Path()
            fire.move(to: CGPoint(x: x - 2.2 * s, y: y + 5 * s))
            fire.addLine(to: CGPoint(x: x, y: y + (5 + f) * s))
            fire.addLine(to: CGPoint(x: x + 2.2 * s, y: y + 5 * s))
            fire.closeSubpath()
            ctx.fill(fire, with: .color(color(0xFF8A1F)))
        }
        var fins = Path()
        fins.move(to: CGPoint(x: x - 2 * s, y: y + 1 * s))
        fins.addLine(to: CGPoint(x: x - 4.5 * s, y: y + 5.5 * s))
        fins.addLine(to: CGPoint(x: x - 2 * s, y: y + 4.5 * s))
        fins.move(to: CGPoint(x: x + 2 * s, y: y + 1 * s))
        fins.addLine(to: CGPoint(x: x + 4.5 * s, y: y + 5.5 * s))
        fins.addLine(to: CGPoint(x: x + 2 * s, y: y + 4.5 * s))
        ctx.fill(fins, with: .color(color(0xE5484D)))
        var body = Path()
        body.move(to: CGPoint(x: x, y: y - 7 * s))
        body.addQuadCurve(to: CGPoint(x: x + 2.4 * s, y: y - 1 * s), control: CGPoint(x: x + 2.4 * s, y: y - 5 * s))
        body.addLine(to: CGPoint(x: x + 2.4 * s, y: y + 5 * s))
        body.addLine(to: CGPoint(x: x - 2.4 * s, y: y + 5 * s))
        body.addLine(to: CGPoint(x: x - 2.4 * s, y: y - 1 * s))
        body.addQuadCurve(to: CGPoint(x: x, y: y - 7 * s), control: CGPoint(x: x - 2.4 * s, y: y - 5 * s))
        ctx.fill(body, with: .color(color(0xEEF2FF)))
        ctx.fill(Path(ellipseIn: CGRect(x: x - 1.2 * s, y: y - 2.5 * s, width: 2.4 * s, height: 2.4 * s)), with: .color(color(0x3B82F6)))
    }

    /// Icons for power-ups SF Symbols has nothing for, drawn white into `r`. Returns false for the rest.
    @discardableResult
    static func powerIcon(_ ctx: inout GraphicsContext, _ p: SmashPower, in r: CGRect) -> Bool {
        let u = min(r.width, r.height) / 10, cx = r.midX, cy = r.midY
        let white = Color.white
        switch p {
        case .rocket:
            var l = ctx
            l.translateBy(x: cx, y: cy)
            l.rotate(by: .degrees(35))
            var fins = Path()
            fins.move(to: CGPoint(x: -1.6 * u, y: 0.5 * u)); fins.addLine(to: CGPoint(x: -3.6 * u, y: 4.4 * u)); fins.addLine(to: CGPoint(x: -1.6 * u, y: 3.6 * u))
            fins.move(to: CGPoint(x: 1.6 * u, y: 0.5 * u)); fins.addLine(to: CGPoint(x: 3.6 * u, y: 4.4 * u)); fins.addLine(to: CGPoint(x: 1.6 * u, y: 3.6 * u))
            l.fill(fins, with: .color(white))
            var body = Path()
            body.move(to: CGPoint(x: 0, y: -5 * u))
            body.addQuadCurve(to: CGPoint(x: 1.9 * u, y: -0.5 * u), control: CGPoint(x: 1.9 * u, y: -3.6 * u))
            body.addLine(to: CGPoint(x: 1.9 * u, y: 4 * u)); body.addLine(to: CGPoint(x: -1.9 * u, y: 4 * u))
            body.addLine(to: CGPoint(x: -1.9 * u, y: -0.5 * u))
            body.addQuadCurve(to: CGPoint(x: 0, y: -5 * u), control: CGPoint(x: -1.9 * u, y: -3.6 * u))
            l.fill(body, with: .color(white))
            l.fill(Path(ellipseIn: CGRect(x: -0.9 * u, y: -2 * u, width: 1.8 * u, height: 1.8 * u)), with: .color(.black.opacity(0.35)))
            return true
        case .magnet:
            // a horseshoe magnet, open end down, with light tips
            var shoe = Path()
            shoe.addArc(center: CGPoint(x: cx, y: cy - 0.5 * u), radius: 3 * u, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            shoe.addLine(to: CGPoint(x: cx + 3 * u, y: cy + 3 * u))
            shoe.move(to: CGPoint(x: cx - 3 * u, y: cy - 0.5 * u))
            shoe.addLine(to: CGPoint(x: cx - 3 * u, y: cy + 3 * u))
            ctx.stroke(shoe, with: .color(white), style: StrokeStyle(lineWidth: 2.2 * u, lineCap: .butt))
            for x in [cx - 3 * u, cx + 3 * u] {
                ctx.fill(Path(CGRect(x: x - 1.1 * u, y: cy + 3 * u, width: 2.2 * u, height: 1.6 * u)), with: .color(white.opacity(0.6)))
            }
            return true
        case .cannon:
            // two little guns with a pellet between them
            for x in [cx - 3.2 * u, cx + 3.2 * u] {
                ctx.fill(Path(roundedRect: CGRect(x: x - 1.6 * u, y: cy + 0.5 * u, width: 3.2 * u, height: 3.5 * u), cornerRadius: 0.6 * u), with: .color(white))
                ctx.fill(Path(CGRect(x: x - 0.8 * u, y: cy - 3.5 * u, width: 1.6 * u, height: 4.5 * u)), with: .color(white))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: cx - 1 * u, y: cy - 4.5 * u, width: 2 * u, height: 2 * u)), with: .color(white))
            return true
        default:
            return false
        }
    }

    static func capsule(_ ctx: inout GraphicsContext, _ d: SmashEngine.Drop, clock: Double = 0) {
        var fill = tint(d.item)
        // a mystery capsule shimmers through colors
        if d.item == .mystery { fill = mix(0x8B5CF6, palette[Int(d.spin * 6) % 8], 0.35 + 0.15 * sin(d.spin * 10)) }
        let pulse = 1 + 0.06 * sin(d.spin * 8)
        if case .bonus(let n) = d.item {
            // a coin-like capsule with its value on it
            let r = CGRect(x: d.x - 13, y: d.y - 6.5, width: 26, height: 13)
            ctx.fill(Path(roundedRect: r.insetBy(dx: -2, dy: -2), cornerRadius: 9), with: .color(color(fill, 0.25)))
            ctx.fill(Path(roundedRect: r, cornerRadius: 6.5),
                     with: .linearGradient(Gradient(colors: [color(lighter(fill)), color(darker(fill))]),
                                           startPoint: CGPoint(x: 0, y: r.minY), endPoint: CGPoint(x: 0, y: r.maxY)))
            ctx.stroke(Path(roundedRect: r.insetBy(dx: 1.2, dy: 1.2), cornerRadius: 5.3), with: .color(.white.opacity(0.6)), lineWidth: 0.8)
            // a glint sweeping across now and then
            let g = (d.spin * 0.8).truncatingRemainder(dividingBy: 1)
            if g < 0.35 {
                var l = ctx
                l.clip(to: Path(roundedRect: r, cornerRadius: 6.5))
                let gx = r.minX - 6 + (r.width + 12) * g / 0.35
                l.fill(Path(CGRect(x: gx - 3, y: r.minY, width: 6, height: r.height)), with: .color(.white.opacity(0.45)))
            }
            ctx.draw(Text("\(n)").font(.system(size: 8, weight: .black, design: .rounded)).foregroundColor(color(0x2A1A00)),
                     at: CGPoint(x: d.x, y: d.y + 0.3))
            return
        }
        let r = CGRect(x: d.x - 13 * pulse, y: d.y - 6.5 * pulse, width: 26 * pulse, height: 13 * pulse)
        ctx.fill(Path(roundedRect: r.insetBy(dx: -2, dy: -2), cornerRadius: 9), with: .color(color(fill, 0.3)))
        ctx.fill(Path(roundedRect: r, cornerRadius: 6.5), with: .color(color(fill)))
        ctx.stroke(Path(roundedRect: r, cornerRadius: 6.5), with: .color(.white.opacity(0.85)), lineWidth: 1)
        if d.item == .mystery {
            ctx.draw(Text("?").font(.system(size: 10, weight: .black, design: .rounded)).foregroundColor(.white), at: CGPoint(x: d.x, y: d.y))
            return
        }
        let iconBox = CGRect(x: d.x - 4.5, y: d.y - 4.5, width: 9, height: 9)
        if case .power(let p) = d.item, powerIcon(&ctx, p, in: iconBox.insetBy(dx: -0.5, dy: -0.5)) { return }
        var symbol = ctx.resolve(Image(systemName: d.item.symbol))
        symbol.shading = .color(.white)
        ctx.draw(symbol, in: iconBox)
    }

    /// A fading streak behind the ball, in its kind's trail color and width.
    static func trail(_ ctx: inout GraphicsContext, _ b: SmashEngine.Ball, look: SmashBallLook, r: Double) {
        guard !b.stuck, !b.trail.isEmpty else { return }
        let pts = b.trail.map { CGPoint(x: $0.x, y: $0.y) } + [CGPoint(x: b.x, y: b.y)]
        let n = Double(pts.count)
        for k in 1..<pts.count {
            let f = Double(k) / n
            var seg = Path()
            seg.move(to: pts[k - 1])
            seg.addLine(to: pts[k])
            ctx.stroke(seg, with: .color(color(look.trail, 0.18 * f)), style: StrokeStyle(lineWidth: 2 * r * look.trailWidth * f * 1.9, lineCap: .round))
            ctx.stroke(seg, with: .color(color(look.trail, 0.55 * f)), style: StrokeStyle(lineWidth: 2 * r * look.trailWidth * f, lineCap: .round))
        }
    }

    static func ball(_ ctx: inout GraphicsContext, x: Double, y: Double, r: Double, look: SmashBallLook, tumble: Double,
                     spin: Double = 0, spinAngle: Double = 0) {
        ctx.fill(Path(ellipseIn: CGRect(x: x - r * 2.2, y: y - r * 2.2, width: r * 4.4, height: r * 4.4)),
                 with: .radialGradient(Gradient(colors: [color(look.glow, 0.45), color(look.glow, 0)]),
                                       center: CGPoint(x: x, y: y), startRadius: r * 0.5, endRadius: r * 2.2))
        switch look.shape {
        case .round:
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                     with: .radialGradient(Gradient(colors: [.white, color(look.core)]),
                                           center: CGPoint(x: x - r * 0.35, y: y - r * 0.35), startRadius: 0, endRadius: r * 1.2))
            if abs(spin) > 0.05 {
                // a seam that turns with the spin, brighter the harder it spins
                var l = ctx
                l.clip(to: Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)))
                l.translateBy(x: x, y: y)
                l.rotate(by: .radians(spinAngle))
                let a = min(0.85, 0.3 + abs(spin) / SmashEngine.maxSpin * 0.55)
                l.stroke(Path(ellipseIn: CGRect(x: -r * 0.45, y: -r * 1.2, width: r * 0.9, height: r * 2.4)),
                         with: .color(color(0xE5484D, a)), lineWidth: max(1, r * 0.3))
            }
        case .pill:
            var l = ctx
            l.translateBy(x: x, y: y)
            l.rotate(by: .radians(tumble))
            let body = CGRect(x: -r * 1.9, y: -r * 0.95, width: r * 3.8, height: r * 1.9)
            l.fill(Path(roundedRect: body, cornerRadius: r * 0.95), with: .color(color(look.core)))
            l.fill(Path(roundedRect: CGRect(x: 0, y: body.minY, width: body.width / 2, height: body.height), cornerRadius: r * 0.95),
                   with: .color(color(look.glow)))
            l.fill(Path(roundedRect: CGRect(x: body.minX + r * 0.5, y: body.minY + r * 0.3, width: r * 1.6, height: r * 0.4), cornerRadius: r * 0.2),
                   with: .color(.white.opacity(0.7)))
        }
    }

    // MARK: Color helpers

    static func lighter(_ hex: UInt32) -> UInt32 { mix(hex, 0xFFFFFF, 0.3) }
    static func darker(_ hex: UInt32) -> UInt32 { mix(hex, 0x000000, 0.25) }
    static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> UInt32 {
        func ch(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xFF) }
        func m(_ s: UInt32) -> UInt32 { UInt32((ch(a, s) * (1 - t) + ch(b, s) * t).rounded()) << s }
        return m(16) | m(8) | m(0)
    }
}
