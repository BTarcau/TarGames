import SwiftUI
import BeeKingdomCore

/// A bee flying from the die that sent it to the meadow it lands on.
struct BeeFlight: Equatable {
    var id = UUID()
    var from: CGPoint
    var to: CGPoint
    var color: Color
    var start = Date.now
    #if DEBUG
    /// Testing: `-slowBee` slows the flight down.
    static let duration: Double = ProcessInfo.processInfo.arguments.contains("-slowBee") ? 6 : 0.75
    #else
    static let duration: Double = 0.75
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
