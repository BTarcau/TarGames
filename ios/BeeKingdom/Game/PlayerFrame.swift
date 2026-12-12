import SwiftUI

/// A bold line in the player's hive color right at the edge of the screen, following its
/// rounded corners, with a strong glow inward: whose phone this is (or, passing one phone, who's
/// holding it) at a glance.
///
/// It's never still: 15 points spaced evenly round the edge each wander on their own slow random
/// curves, lighter or deeper in shade (always the hive's own hue) and stronger or fainter, and the
/// line blends smoothly from each point to the next. The glow is the line itself blurred inward,
/// so it carries the same shade and strength as the edge beside it. With Reduce Motion it holds
/// still.
struct PlayerFrame: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Fresh random curves for every frame shown, so no two games breathe the same way.
    @State private var drift = Drift()

    var body: some View {
        GeometryReader { geo in
            if reduceMotion {
                still
            } else {
                TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
                    living(at: timeline.date.timeIntervalSinceReferenceDate, size: geo.size)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous) }

    private var still: some View {
        shape.strokeBorder(color, lineWidth: 4)
            .shadow(color: color.opacity(0.6), radius: 5)
            .shadow(color: color.opacity(0.7), radius: 14)
    }

    /// The frame at time `t`: the points' colors joined round the edge, then the line drawn crisp
    /// over two blurred, wider copies of itself for the glow.
    private func living(at t: Double, size: CGSize) -> some View {
        let angles = Self.pointAngles(in: size)
        let start = angles[0]
        var stops = angles.indices.map { i in
            Gradient.Stop(color: drift.point(i, of: color, at: t),
                          location: angles[i] >= start ? angles[i] - start : angles[i] - start + 1)
        }
        stops.append(Gradient.Stop(color: stops[0].color, location: 1))
        let ring = AngularGradient(stops: stops, center: .center, angle: .radians(start * 2 * .pi))
        return ZStack {
            shape.strokeBorder(ring, lineWidth: 14).blur(radius: 9).opacity(0.5)
            shape.strokeBorder(ring, lineWidth: 7).blur(radius: 3).opacity(0.8)
            shape.strokeBorder(ring, lineWidth: 4.5)
        }
        .drawingGroup()
    }

    /// Where the points sit, as fractions of a turn clockwise from the right (as SwiftUI measures
    /// angles), spaced evenly along the edge itself rather than by angle, so the short top and
    /// bottom get no more and no fewer than their share. The first is the middle of the top.
    private static func pointAngles(in size: CGSize) -> [Double] {
        let w = Double(size.width), h = Double(size.height)
        let perimeter = 2 * (w + h)
        return (0..<Drift.points).map { i in
            var s = Double(i) / Double(Drift.points) * perimeter
            // Walk clockwise from the top middle: rest of the top, right side, bottom, left side, top again.
            let (x, y): (Double, Double)
            if s < w / 2 { (x, y) = (w / 2 + s, 0) }
            else if (s - w / 2) < h { s -= w / 2; (x, y) = (w, s) }
            else if (s - w / 2 - h) < w { s -= w / 2 + h; (x, y) = (w - s, h) }
            else if (s - 1.5 * w - h) < h { s -= 1.5 * w + h; (x, y) = (0, h - s) }
            else { s -= 1.5 * w + 2 * h; (x, y) = (s, 0) }
            let a = atan2(y - h / 2, x - w / 2) / (2 * .pi)
            return a < 0 ? a + 1 : a
        }
    }

    /// The screen's own corner rounding, so the line hugs the glass all the way round: iPhones and
    /// iPads without a Home button have rounded screens, older ones square corners. Apple doesn't
    /// publish the radius, so it goes by the screen's size in points; where two models share a
    /// size, the rounder one is taken, since a line rounder than the glass stays on screen where
    /// a squarer one would be cut off at the corners.
    static var cornerRadius: CGFloat {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.keyWindow
        guard (window?.safeAreaInsets.bottom ?? 0) > 0 else { return 0 }
        if UIDevice.current.userInterfaceIdiom == .pad { return 18 }
        let size = UIScreen.main.bounds.size
        switch (min(size.width, size.height), max(size.width, size.height)) {
        case (375, 812): return 44      // iPhone X, XS, 11 Pro, 12 mini, 13 mini
        case (414, 896): return 41.5    // iPhone XR, XS Max, 11, 11 Pro Max
        case (390, 844): return 47.33   // iPhone 12, 12 Pro, 13, 13 Pro, 14, 16e
        case (428, 926): return 53.33   // iPhone 12 Pro Max, 13 Pro Max, 14 Plus
        case (393, 852), (430, 932): return 55  // iPhone 14 Pro to 16, and their Plus / Pro Max
        default: return 62              // iPhone 16 Pro, 17 and later
        }
    }
}

/// Slow random curves, two for each point round the edge (its shade and its strength): each is
/// two sine waves with random speeds and phases added together, so it wanders smoothly with no
/// rhythm you can feel.
private struct Drift {
    static let points = 15

    private struct Wave { let speed: Double, phase: Double }
    private let shade: [[Wave]]
    private let strength: [[Wave]]

    init() {
        func curve() -> [Wave] {
            // Periods from about 3 to 16 seconds.
            (0..<2).map { _ in Wave(speed: Double.random(in: 0.4...2.0), phase: Double.random(in: 0..<(2 * .pi))) }
        }
        shade = (0..<Self.points).map { _ in curve() }
        strength = (0..<Self.points).map { _ in curve() }
    }

    /// From -1 to 1.
    private func value(_ waves: [Wave], _ t: Double) -> Double {
        waves.reduce(0) { $0 + sin(t * $1.speed + $1.phase) } / Double(waves.count)
    }

    /// Point `i`'s color at time `t`: the hive's own hue, a shade lighter and paler or deeper and
    /// richer, and from faint to full strength. Both lean dark and solid: each curve is bent so
    /// it spends most of its time there, and only now and then lifts lighter and fainter.
    func point(_ i: Int, of color: Color, at t: Double) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard UIColor(color).getHue(&h, saturation: &s, brightness: &b, alpha: &a) else { return color }
        // 0 is darkest, 1 lightest; squaring-and-more keeps it near 0 most of the time.
        let light = pow((value(shade[i], t) + 1) / 2, 2.2)
        let shift = light * 1.6 - 0.6          // from -0.6 (deeper) to 1 (lighter)
        let sat = min(1, max(0, Double(s) - 0.15 * shift))
        let bri = min(1, max(0, Double(b) + 0.22 * shift))
        // 1 is full strength; bent the other way so it stays near full most of the time.
        let strength = 1 - pow((1 - value(strength[i], t)) / 2, 2.2)
        return Color(hue: Double(h), saturation: sat, brightness: bri, opacity: Double(a) * (0.2 + 0.8 * strength))
    }
}
