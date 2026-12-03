import SwiftUI

// The small card icons, drawn as shapes on a 16-unit square (ported from the web's art.js),
// plus the honeycomb hexagon used for points and claim tracks.

/// Maps a point on the 16 × 16 drawing square into `rect`.
private func p(_ x: CGFloat, _ y: CGFloat, _ r: CGRect) -> CGPoint {
    CGPoint(x: r.minX + x / 16 * r.width, y: r.minY + y / 16 * r.height)
}

/// A drop of nectar.
struct NectarDrop: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        path.move(to: p(8, 1.5, r))
        path.addCurve(to: p(3.6, 10.2, r), control1: p(6.1, 4.9, r), control2: p(3.6, 7.4, r))
        path.addArc(center: p(8, 10.2, r), radius: 4.4 / 16 * r.width, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        path.addCurve(to: p(8, 1.5, r), control1: p(12.4, 7.4, r), control2: p(9.9, 4.9, r))
        path.closeSubpath()
        return path
    }
}

/// A scalloped pollen grain.
struct PollenGrain: Shape {
    func path(in r: CGRect) -> Path {
        let n = 12, step = Double.pi * 2 / Double(n)
        func at(_ radius: CGFloat, _ a: Double) -> CGPoint { p(8 + radius * cos(a), 8 + radius * sin(a), r) }
        var path = Path()
        path.move(to: at(5, 0))
        for k in 0..<n {
            path.addQuadCurve(to: at(5, Double(k + 1) * step), control: at(6.3, (Double(k) + 0.5) * step))
        }
        path.closeSubpath()
        return path
    }
}

/// The Waggle Dance: a figure eight with the waggle run through the middle.
struct WaggleDance: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        path.move(to: p(8, 8, r))
        path.addCurve(to: p(1.8, 8, r), control1: p(5.4, 4, r), control2: p(1.8, 5, r))
        path.addCurve(to: p(8, 8, r), control1: p(1.8, 11, r), control2: p(5.4, 12, r))
        path.addCurve(to: p(14.2, 8, r), control1: p(10.6, 4, r), control2: p(14.2, 5, r))
        path.addCurve(to: p(8, 8, r), control1: p(14.2, 11, r), control2: p(10.6, 12, r))
        // the waggle
        let xs: [CGFloat] = [4.9, 5.8, 6.7, 7.6, 8.5, 9.4, 10.3, 11.0]
        let ys: [CGFloat] = [8, 7.1, 8.9, 7.1, 8.9, 7.1, 8.9, 8]
        path.move(to: p(xs[0], ys[0], r))
        for i in 1..<xs.count { path.addLine(to: p(xs[i], ys[i], r)) }
        return path
    }
}

/// The Buzz: a zig-zag sound wave.
struct BuzzWave: Shape {
    func path(in r: CGRect) -> Path {
        let pts: [(CGFloat, CGFloat)] = [(1.2, 8), (2.7, 5.6), (4.5, 10.4), (6.3, 4.4), (8, 11.6), (9.8, 4.4), (11.5, 10.4), (13.3, 5.6), (14.8, 8)]
        var path = Path()
        path.move(to: p(pts[0].0, pts[0].1, r))
        for pt in pts.dropFirst() { path.addLine(to: p(pt.0, pt.1, r)) }
        return path
    }
}

/// A pointy-top hexagon filling its frame.
struct Hexagon: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: r.midX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.25))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.75))
        path.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.75))
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + r.height * 0.25))
        path.closeSubpath()
        return path
    }
}

/// The icon for a claim track's dance, at a given size.
struct TrackIcon: View {
    let isDance: Bool
    let size: CGFloat
    var body: some View {
        Group {
            if isDance {
                WaggleDance().stroke(Theme.Card.dance, style: StrokeStyle(lineWidth: size * 0.085, lineCap: .round, lineJoin: .round))
            } else {
                BuzzWave().stroke(Theme.Card.buzz, style: StrokeStyle(lineWidth: size * 0.085, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: size, height: size)
    }
}
