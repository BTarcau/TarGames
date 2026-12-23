import SwiftUI

// Webs' look: Bee Kingdom's old-print paper and type (Theme, Fell), with silk, dew and a
// painted garden spider.

enum WebsTheme {
    static let silk = Color(light: 0xbcd3e4, dark: 0x3f6079)
    static let silkLine = Color(light: 0x6f94b1, dark: 0x86adca)
    static let web = Color(light: 0xd9c9a3, dark: 0x4a3f2d)
    static let dew = Color(light: 0x4f86b8, dark: 0x8dbbe0)
    static let bridge = Theme.honey
    static let bridgeLine = Color(light: 0xa57d24, dark: 0xf6dc8e)
    static let hint = Color(light: 0x2f7a52, dark: 0x7cc79c)
}

/// The painted garden spider, facing up, on a square (design/make-webs-spider.py cuts it out).
struct WebsSpider: View {
    var size: CGFloat = 40

    var body: some View {
        Image("WebsSpider")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The painting of the web, the lavender and the spider, as a framed old print.
struct WebsPainting: View {
    var body: some View {
        Image("WebsPainting")
            .resizable()
            .scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.1), radius: 8, y: 4)
            .accessibilityHidden(true)
    }
}

/// An orb web filling its frame, drawn in fine lines.
struct WebsOrb: View {
    var spokes = 14
    var rounds = 8
    var color = WebsTheme.web
    /// Where the middle is, as a part of the frame.
    var middle = UnitPoint(x: 0.5, y: 0.5)

    var body: some View {
        Canvas { ctx, size in
            let hub = CGPoint(x: size.width * middle.x, y: size.height * middle.y)
            let far = CGSize(width: size.width * 0.5, height: size.height * 0.5)
            func at(_ k: Int, _ f: CGFloat) -> CGPoint {
                let i = k % spokes
                let a = (Double(i) + 0.16 * sin(Double(i) * 2.4)) / Double(spokes) * 2 * .pi - .pi / 2
                let wide = f * (1 + 0.05 * sin(CGFloat(i) * 3.7))
                return CGPoint(x: hub.x + cos(a) * far.width * wide, y: hub.y + sin(a) * far.height * wide)
            }
            var lines = Path(), rings = Path()
            for k in 0..<spokes { lines.move(to: hub); lines.addLine(to: at(k, 1.5)) }
            for r in 1...rounds {
                let f = CGFloat(r) / CGFloat(rounds) * 0.96
                for k in 0..<spokes {
                    let a = at(k, f), b = at(k + 1, f), mid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                    let sag = CGPoint(x: mid.x + (hub.x - mid.x) * 0.16, y: mid.y + (hub.y - mid.y) * 0.16)
                    rings.move(to: a)
                    rings.addQuadCurve(to: b, control: sag)
                }
            }
            ctx.stroke(lines, with: .color(color), lineWidth: 1)
            ctx.stroke(rings, with: .color(color), lineWidth: 0.8)
        }
        .accessibilityHidden(true)
    }
}
