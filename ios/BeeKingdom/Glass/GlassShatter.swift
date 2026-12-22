import AVFoundation
import SwiftUI

// The end of a game: each loser's glass cracks, piece by piece, into shards that jump and fall
// off the screen: a burst of breaking glass, then fragments tinkling as they fall, cut from real
// recordings (Gravity Sound, CC BY 4.0, from Wikimedia Commons; see design/glass-sounds.md).

/// Where the board's squares are, shared by the board and the falling glass.
enum GlassBoardMetrics {
    /// The wooden rim around the play area.
    static func inset(width: CGFloat) -> CGFloat { (width * 0.022).rounded() }
    static func cell(width: CGFloat, squares: Int) -> CGFloat { (width - 2 * inset(width: width)) / CGFloat(squares) }
}

/// The losers' pieces and the shards they break into, worked out once when the game ends.
struct GlassShatter: Equatable {
    struct Piece: Equatable {
        var player: Int
        var cells: [GlassCell]
        var tint: Color
        /// Seconds after the start when it breaks.
        var at: Double
    }

    /// One triangle of glass, in board squares (so it can be drawn at any size).
    struct Shard: Equatable {
        var piece: Int
        var points: [CGPoint]      // around its middle
        var centre: CGPoint        // where it starts
        var velocity: CGVector     // squares a second
        var spin: Double           // radians a second
    }

    let id = UUID()
    let start = Date()
    let losers: Set<Int>
    let size: Int
    let pieces: [Piece]
    let shards: [Shard]

    /// When each piece cracks, soonest first.
    var breakTimes: [Double] { pieces.map(\.at).sorted() }
    /// When the last shard has fallen away.
    var duration: Double { (pieces.map(\.at).max() ?? 0) + 2.4 }

    static func == (a: GlassShatter, b: GlassShatter) -> Bool { a.id == b.id }

    static func make(game: GlassGame, losers: [Int], tint: (Int) -> Color, size: Int) -> GlassShatter {
        var rng = SplitMix(seed: UInt64(game.history.count) &* 0x9e3779b97f4a7c15 &+ 17)
        // the worst score breaks first; each loser's pieces go one after another, newest first,
        // and the next loser starts while the last is still falling
        let order = game.standings().map(\.player).reversed().filter(losers.contains)
        var pieces: [Piece] = []
        for (k, p) in order.enumerated() {
            let mine = game.history.filter { $0.player == p }.reversed()
            let gap = min(0.11, 1.6 / Double(max(1, mine.count)))
            for (i, played) in mine.enumerated() {
                pieces.append(Piece(player: p, cells: played.move.cells, tint: tint(p),
                                    at: 0.9 + Double(k) * 0.45 + Double(i) * gap + rng.next() * 0.04))
            }
        }
        var shards: [Shard] = []
        for (i, piece) in pieces.enumerated() {
            let mid = CGPoint(x: Double(piece.cells.map(\.x).reduce(0, +)) / Double(piece.cells.count) + 0.5,
                              y: Double(piece.cells.map(\.y).reduce(0, +)) / Double(piece.cells.count) + 0.5)
            let kick = CGVector(dx: (rng.next() - 0.5) * 3, dy: -2 - rng.next() * 3)
            for c in piece.cells {
                // each square breaks into four triangles about a point near its middle
                let x = Double(c.x), y = Double(c.y)
                let hub = CGPoint(x: x + 0.5 + (rng.next() - 0.5) * 0.4, y: y + 0.5 + (rng.next() - 0.5) * 0.4)
                let corners = [CGPoint(x: x, y: y), CGPoint(x: x + 1, y: y), CGPoint(x: x + 1, y: y + 1), CGPoint(x: x, y: y + 1)]
                for k in 0..<4 {
                    let tri = [hub, corners[k], corners[(k + 1) % 4]]
                    let centre = CGPoint(x: tri.map(\.x).reduce(0, +) / 3, y: tri.map(\.y).reduce(0, +) / 3)
                    let out = CGVector(dx: centre.x - mid.x, dy: centre.y - mid.y)
                    shards.append(Shard(
                        piece: i,
                        points: tri.map { CGPoint(x: $0.x - centre.x, y: $0.y - centre.y) },
                        centre: centre,
                        velocity: CGVector(dx: kick.dx + out.dx * (2 + rng.next() * 3) + (rng.next() - 0.5) * 2,
                                           dy: kick.dy + out.dy * (2 + rng.next() * 3) - rng.next() * 2),
                        spin: (rng.next() - 0.5) * 14))
                }
            }
        }
        return GlassShatter(losers: Set(losers), size: size, pieces: pieces, shards: shards)
    }

    private init(losers: Set<Int>, size: Int, pieces: [Piece], shards: [Shard]) {
        self.losers = losers
        self.size = size
        self.pieces = pieces
        self.shards = shards
    }
}

/// A small, repeatable random source, so a game's glass always breaks the same way.
private struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        z ^= z >> 31
        return Double(z >> 11) / Double(1 << 53)
    }
}

/// Draws the losers' pieces whole until they crack, then their shards jumping and falling off the
/// bottom of the screen. Sits over the whole screen and takes no touches.
struct GlassShatterLayer: View {
    let model: GlassModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let s = model.shatter {
            GeometryReader { box in
                let origin = box.frame(in: .global).origin
                TimelineView(.animation) { timeline in
                    let t = timeline.date.timeIntervalSince(s.start)
                    Canvas { ctx, size in
                        guard t < s.duration else { return }
                        let board = model.boardFrame.offsetBy(dx: -origin.x, dy: -origin.y)
                        draw(&ctx, s, t: t, board: board, screen: size)
                    }
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ s: GlassShatter, t: Double, board: CGRect, screen: CGSize) {
        let inset = GlassBoardMetrics.inset(width: board.width)
        let cell = GlassBoardMetrics.cell(width: board.width, squares: s.size)
        let dark = scheme == .dark
        func at(_ p: CGPoint) -> CGPoint { CGPoint(x: board.minX + inset + p.x * cell, y: board.minY + inset + p.y * cell) }

        // pieces not broken yet, whole
        for piece in s.pieces where t < piece.at {
            let all = Set(piece.cells)
            for c in piece.cells {
                let r = CGRect(origin: at(CGPoint(x: c.x, y: c.y)), size: CGSize(width: cell, height: cell))
                GlassDraw.square(&ctx, r, piece.tint, dark: dark, joins: .of(c, in: all))
            }
        }
        // a white flash as each piece cracks
        for piece in s.pieces where t >= piece.at && t < piece.at + 0.12 {
            let a = 1 - (t - piece.at) / 0.12
            for c in piece.cells {
                let r = CGRect(origin: at(CGPoint(x: c.x, y: c.y)), size: CGSize(width: cell, height: cell))
                ctx.fill(Path(r), with: .color(.white.opacity(0.7 * a)))
            }
        }
        // the shards
        let gravity = 34.0   // squares a second, every second
        for shard in s.shards {
            let piece = s.pieces[shard.piece]
            let dt = t - piece.at
            guard dt >= 0 else { continue }
            var centre: CGPoint, angle: Double, alpha: Double
            if reduceMotion {
                // no flying glass: the shards just fade where they were
                centre = shard.centre; angle = 0; alpha = max(0, 1 - dt / 0.5)
            } else {
                centre = CGPoint(x: shard.centre.x + shard.velocity.dx * dt,
                                 y: shard.centre.y + shard.velocity.dy * dt + 0.5 * gravity * dt * dt)
                angle = shard.spin * dt
                alpha = 1
            }
            guard alpha > 0 else { continue }
            let p = at(centre)
            guard p.y < screen.height + cell * 2 else { continue }
            var path = Path()
            let pts = shard.points.map { q -> CGPoint in
                let x = q.x * cos(angle) - q.y * sin(angle), y = q.x * sin(angle) + q.y * cos(angle)
                return CGPoint(x: p.x + x * cell, y: p.y + y * cell)
            }
            path.addLines(pts)
            path.closeSubpath()
            ctx.fill(path, with: .color(piece.tint.opacity(0.82 * alpha)))
            ctx.stroke(path, with: .color(.white.opacity(0.55 * alpha)), lineWidth: 0.8)
        }
    }
}

/// The glass sounds, cut from real recordings (design/glass-sounds.md): one big burst as the
/// glass breaks, then small tinkles of the pieces falling. A few players per tinkle so they can
/// overlap. They play as ambient audio, so the ring switch silences them.
@MainActor
enum GlassSound {
    private static var burstPlayer: AVAudioPlayer?
    private static var tinkles: [[AVAudioPlayer]] = []
    private static var turn = 0

    private static func load(_ name: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { return nil }
        let p = try? AVAudioPlayer(contentsOf: url)
        p?.prepareToPlay()
        return p
    }

    private static func prepare() {
        guard burstPlayer == nil else { return }
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        burstPlayer = load("glass-burst")
        tinkles = (1...6).map { i in (0..<3).compactMap { _ in load("glass-tinkle-\(i)") } }
    }

    /// The glass exploding.
    static func burst() {
        prepare()
        burstPlayer?.currentTime = 0
        burstPlayer?.play()
    }

    /// A few fragments of glass falling, quieter as `volume` drops.
    static func tinkle(volume: Double) {
        prepare()
        guard !tinkles.isEmpty else { return }
        turn += 1
        let list = tinkles[Int.random(in: 0..<tinkles.count)]
        guard !list.isEmpty else { return }
        let p = list[turn % list.count]
        p.volume = Float(max(0, min(1, volume)))
        p.currentTime = 0
        p.play()
    }
}
