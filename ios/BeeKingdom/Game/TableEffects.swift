import SwiftUI
import BeeKingdomCore

/// How much slower than first made the table's moves play (bees flying, landing, settling, the
/// wasps' turn). The dice are left as they are.
enum Pace {
    static let slow: Double = 1.35
}

/// A bee flying from the die that sent it to the meadow it lands on.
struct BeeFlight: Equatable {
    var id = UUID()
    var from: CGPoint
    var to: CGPoint
    var color: Color
    var start = Date.now
    #if DEBUG
    /// Testing: `-slowBee` slows the flight down.
    static let duration: Double = ProcessInfo.processInfo.arguments.contains("-slowBee") ? 6 : 0.75 * Pace.slow
    #else
    static let duration: Double = 0.75 * Pace.slow
    #endif
}

struct BeeFlightView: View {
    let flight: BeeFlight

    var body: some View {
        TimelineView(.animation) { context in
            let t = min(1, context.date.timeIntervalSince(flight.start) / BeeFlight.duration)
            let e = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
            // A curve up and over, a little to the side, like a bee finding its way.
            let mid = CGPoint(x: (flight.from.x + flight.to.x) / 2 + (flight.to.x > flight.from.x ? -60 : 60),
                              y: min(flight.from.y, flight.to.y) - 80)
            let x = (1 - e) * (1 - e) * flight.from.x + 2 * (1 - e) * e * mid.x + e * e * flight.to.x
            let y = (1 - e) * (1 - e) * flight.from.y + 2 * (1 - e) * e * mid.y + e * e * flight.to.y
            BeeToken(color: flight.color, size: 30)
                .scaleEffect(1 + 0.45 * sin(t * .pi))
                .rotationEffect(.degrees(sin(t * 40) * 10))
                .shadow(color: .black.opacity(0.25), radius: 6 * sin(t * .pi) + 1, y: 8 * sin(t * .pi))
                .position(x: x, y: y)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The seal stamped on the table when a meadow is claimed: it lands hard, honey cells burst out
/// around it, and it fades. With Reduce Motion it only fades in and out.
struct ClaimStamp: View {
    let name: String
    let meadow: String
    let points: Int
    let color: Color
    let reduceMotion: Bool
    @State private var landed = false
    @State private var burst = false

    var body: some View {
        ZStack {
            if !reduceMotion {
                ForEach(0..<10, id: \.self) { k in
                    let a = Double(k) / 10 * 2 * .pi + 0.3
                    Hexagon()
                        .fill(k.isMultiple(of: 2) ? Theme.Card.honey : color)
                        .overlay(Hexagon().stroke(Theme.Card.honeyLine.opacity(0.6), lineWidth: 1))
                        .frame(width: 16, height: 18)
                        .offset(x: burst ? cos(a) * 130 : 0, y: burst ? sin(a) * 130 : 0)
                        .rotationEffect(.degrees(burst ? Double(k) * 37 : 0))
                        .opacity(burst ? 0 : 1)
                }
            }
            VStack(spacing: 6) {
                ZStack {
                    Image(systemName: "seal.fill")
                        .font(.system(size: 132))
                        .foregroundStyle(color)
                        .shadow(color: .black.opacity(0.3), radius: landed ? 4 : 18, y: landed ? 2 : 14)
                    Image(systemName: "seal")
                        .font(.system(size: 112))
                        .foregroundStyle(.white.opacity(0.45))
                    VStack(spacing: 0) {
                        Text("Claimed")
                            .font(.custom(Fell.smallCaps, size: 24))
                        Text("+\(points)")
                            .font(.custom(Fell.roman, size: 30))
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 1, y: 1)
                }
                .rotationEffect(.degrees(landed ? -8 : -30))
                .scaleEffect(landed ? 1 : 2.3)
                Text("\(meadow)\nfor \(name)")
                    .font(.fellItalic(19, .body))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Theme.panel)
                            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(color.opacity(0.6), lineWidth: 1.5))
                    .opacity(landed ? 1 : 0)
            }
        }
        .opacity(reduceMotion ? (landed ? 1 : 0) : 1)
        .onAppear {
            if reduceMotion {
                withAnimation(.easeIn(duration: 0.2)) { landed = true }
            } else {
                withAnimation(.spring(duration: 0.35 * Pace.slow, bounce: 0.35)) { landed = true }
                withAnimation(.easeOut(duration: 0.9 * Pace.slow).delay(0.18 * Pace.slow)) { burst = true }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Confetti for the winner: honey cells, petals and paper strips in the winners' colors, falling
/// and fluttering for a few seconds. Not shown with Reduce Motion.
struct Confetti: View {
    let colors: [Color]
    var duration = 4.5
    @State private var start = Date.now
    @State private var pieces: [Piece]

    init(colors: [Color], count: Int = 90) {
        self.colors = colors
        let n = max(1, colors.count)
        _pieces = State(initialValue: (0..<count).map { _ in
            Piece(x: .random(in: 0...1), delay: .random(in: 0...1.4), speed: .random(in: 0.8...1.3),
                  drift: .random(in: 0.3...1), spin: .random(in: 2...6) * (Bool.random() ? 1 : -1),
                  size: .random(in: 8...14), kind: .random(in: 0...2), color: .random(in: 0...n))
        })
    }

    struct Piece {
        var x: Double, delay: Double, speed: Double, drift: Double, spin: Double, size: Double, kind: Int, color: Int
    }

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(start)
            Canvas { g, size in
                for p in pieces {
                    let life = t - p.delay
                    guard life > 0 else { continue }
                    let y = -20 + life * p.speed * size.height / 5.5
                    guard y < size.height + 30 else { continue }
                    let x = p.x * size.width + sin(life * 2.2 + p.drift * 6) * 26 * p.drift
                    let fade = max(0, min(1, (duration + 1 - life) / 1))
                    var c = g
                    c.opacity = fade
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .radians(life * p.spin))
                    // Turning over as it falls: squash one way.
                    c.scaleBy(x: cos(life * p.spin * 1.3), y: 1)
                    let r = CGRect(x: -p.size / 2, y: -p.size / 2, width: p.size, height: p.size * (p.kind == 1 ? 1.7 : 1.15))
                    let color = p.color < colors.count ? colors[p.color] : Theme.Card.honey
                    switch p.kind {
                    case 0: c.fill(Hexagon().path(in: r), with: .color(color))
                            c.stroke(Hexagon().path(in: r), with: .color(.black.opacity(0.15)), lineWidth: 0.8)
                    case 1: c.fill(Ellipse().path(in: r), with: .color(color))
                    default: c.fill(Path(roundedRect: r.insetBy(dx: 0, dy: r.height * 0.2), cornerRadius: 1.5), with: .color(color))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
