import SwiftUI

// Beeline's tiles, in Bee Kingdom's old-print look: cream paper tiles that stay cream in dark
// mode, each with one big flat shape and a dark ink outline. The six shapes are picked to have
// outlines nobody can mix up, even small, and the colors differ in lightness as well as hue.

enum BeelineShape: Int, CaseIterable {
    case comb, drop, daisy, sun, butterfly, toadstool

    var name: String {
        switch self {
        case .comb: "honeycomb"
        case .drop: "nectar drop"
        case .daisy: "flower"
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
        case .drop:
            p.move(to: CGPoint(x: 50, y: 4))
            p.addCurve(to: CGPoint(x: 20, y: 64), control1: CGPoint(x: 42, y: 24), control2: CGPoint(x: 20, y: 42))
            p.addCurve(to: CGPoint(x: 50, y: 95), control1: CGPoint(x: 20, y: 83), control2: CGPoint(x: 34, y: 95))
            p.addCurve(to: CGPoint(x: 80, y: 64), control1: CGPoint(x: 66, y: 95), control2: CGPoint(x: 80, y: 83))
            p.addCurve(to: CGPoint(x: 50, y: 4), control1: CGPoint(x: 80, y: 42), control2: CGPoint(x: 58, y: 24))
            p.closeSubpath()
        case .daisy:
            for k in 0..<5 {
                let a = Double(k) * .pi * 2 / 5 - .pi / 2
                p.addEllipse(in: CGRect(x: 50 + 27 * cos(a) - 19, y: 51 + 27 * sin(a) - 19, width: 38, height: 38))
            }
            p.addEllipse(in: CGRect(x: 32, y: 33, width: 36, height: 36))
        case .sun:
            for k in 0..<16 {
                let a = Double(k) * .pi / 8 - .pi / 2, r = k % 2 == 0 ? 48.0 : 23.0
                let at = CGPoint(x: 50 + r * cos(a), y: 50 + r * sin(a))
                if k == 0 { p.move(to: at) } else { p.addLine(to: at) }
            }
            p.closeSubpath()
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

    /// Paper-colored marks on top of the color.
    var paperMarks: Path {
        var p = Path()
        switch self {
        case .daisy: p.addEllipse(in: CGRect(x: 39, y: 40, width: 22, height: 22))
        case .toadstool:
            p.addEllipse(in: CGRect(x: 42, y: 17, width: 17, height: 15))
            p.addEllipse(in: CGRect(x: 19, y: 33, width: 14, height: 13))
            p.addEllipse(in: CGRect(x: 67, y: 33, width: 14, height: 13))
        default: break
        }
        return p
    }
}

enum BeelineColors {
    static let fills: [Color] = [
        Color(hex: 0xc4262e), // red
        Color(hex: 0xf58a1f), // orange
        Color(hex: 0xf7d51d), // yellow
        Color(hex: 0x2c8a3e), // green
        Color(hex: 0x45a6e5), // blue
        Color(hex: 0x6a2c9a)  // purple
    ]
    static let names = ["red", "orange", "yellow", "green", "blue", "purple"]
    /// The four players' bees.
    static let bees: [Color] = [Color(hex: 0xd9a521), Color(hex: 0x6b4f8f), Color(hex: 0x2f7a52), Color(hex: 0xb5482e)]
}

extension BeelineTile {
    var art: BeelineShape { BeelineShape(rawValue: shape) ?? .comb }
    var name: String { "\(BeelineColors.names[color]) \(art.name)" }
}

/// One tile, `size` points square.
struct BeelineTileView: View {
    enum Mark { case none, newest, pending, selected }
    let tile: BeelineTile
    var size: CGFloat
    var mark: Mark = .none

    var body: some View {
        let corner = RoundedRectangle(cornerRadius: size * 0.16, style: .continuous)
        corner
            .fill(LinearGradient(colors: [Theme.Card.paperMid, Theme.Card.paperEdge], startPoint: .top, endPoint: .bottom))
            .overlay {
                Canvas { ctx, box in
                    let s = box.width / 100
                    // a little inside the square, so the ink round the tips isn't cut off
                    ctx.translateBy(x: 50 * s, y: 50 * s)
                    ctx.scaleBy(x: s * 0.92, y: s * 0.92)
                    ctx.translateBy(x: -50, y: -50)
                    let shape = tile.art, ink = Theme.Card.ink
                    let outline = shape.outline
                    ctx.stroke(outline, with: .color(ink), style: StrokeStyle(lineWidth: 9, lineJoin: .round))
                    ctx.fill(outline, with: .color(BeelineColors.fills[tile.color]))
                    let marks = shape.paperMarks
                    if !marks.isEmpty {
                        if shape == .daisy { ctx.stroke(marks, with: .color(ink), lineWidth: 7) }
                        ctx.fill(marks, with: .color(Theme.Card.paper))
                    }
                    if shape == .butterfly {
                        var body = Path(), feelers = Path()
                        body.addRoundedRect(in: CGRect(x: 45.5, y: 30, width: 9, height: 50), cornerSize: CGSize(width: 4.5, height: 4.5))
                        for side in [1.0, -1.0] {
                            feelers.move(to: CGPoint(x: 50, y: 33))
                            feelers.addQuadCurve(to: CGPoint(x: 50 + side * 13, y: 9), control: CGPoint(x: 50 + side * 3, y: 15))
                        }
                        ctx.fill(body, with: .color(ink))
                        ctx.stroke(feelers, with: .color(ink), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    }
                }
                .padding(size * 0.1)
            }
            .overlay { corner.strokeBorder(edge, lineWidth: mark == .none ? max(0.8, size * 0.02) : max(2, size * 0.07)) }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.22), radius: size * 0.04, y: size * 0.03)
            .accessibilityElement()
            .accessibilityLabel(tile.name)
    }

    private var edge: Color {
        switch mark {
        case .none: Theme.Card.rule
        case .newest: Theme.Card.honeyLine
        case .pending, .selected: Theme.Card.dance
        }
    }
}
