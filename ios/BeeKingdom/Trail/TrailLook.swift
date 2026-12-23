import SwiftUI
import UIKit

// Trail's looks (TrailSkin). The earthworm in fall soil is on Bee Kingdom's old-print paper and type (Theme, Fell).
// The paintings live in design/trail and are cut out by design/make-trail-art.py.

/// The looks Trail can wear. The player picks one in Settings on the home screen (TGSettings.swift),
/// which lists every case here: to add a look, add a case with its name and a line about it, then
/// give it its colors, type, ground and board where `TrailSkin.current` is asked.
enum TrailSkin: String, CaseIterable, Identifiable {
    /// A painted earthworm in fall soil, on Bee Kingdom's paper and type.
    case earthworm
    /// The first look: a plain blue trail on a white board, as the web game has it.
    case classic

    static let key = "trail-skin"

    /// The look chosen in Settings; the earthworm until one is chosen.
    static var current: TrailSkin {
        UserDefaults.standard.string(forKey: key).flatMap(TrailSkin.init(rawValue:)) ?? .earthworm
    }

    var id: String { rawValue }

    /// Trail's tile on the home screen in this look.
    var tile: String {
        switch self {
        case .earthworm: "TileTrail"
        case .classic: "TileTrailClassic"
        }
    }

    var name: String {
        switch self {
        case .earthworm: "Earthworm"
        case .classic: "Classic"
        }
    }

    var about: String {
        switch self {
        case .earthworm: "A painted worm in fall soil"
        case .classic: "A plain blue trail"
        }
    }
}

/// Trail's colors, in the look that's chosen.
enum TrailTheme {
    static var plain: Bool { TrailSkin.current == .classic }

    /// For times and counts: IM Fell's old numerals write 1 as an I.
    static func digits(_ style: Font.TextStyle, _ weight: Font.Weight = .semibold) -> Font {
        plain ? .system(style).weight(weight) : .system(style, design: .serif).weight(weight)
    }

    static var bg: Color { plain ? TGTheme.bg : Theme.background }
    static var paper: Color { plain ? TGTheme.paper : Theme.panel }
    static var ink: Color { plain ? TGTheme.ink : Theme.ink }
    static var muted: Color { plain ? TGTheme.muted : Theme.muted }
    static var line: Color { plain ? TGTheme.line : Theme.line }
    static var lineStrong: Color { plain ? TGTheme.lineStrong : Color(light: 0x8a7245, dark: 0x8a7a58) }
    /// Maple-leaf russet on the earthworm's paper.
    static var accent: Color { plain ? TGTheme.accent : Color(light: 0x9a4420, dark: 0xe59a68) }
    static var onAccent: Color { plain ? TGTheme.onAccent : Theme.onAccent }
    /// Solved: moss on the earthworm's paper.
    static var good: Color { plain ? TGTheme.good : Color(light: 0x4f6b2c, dark: 0xaac77e) }
    static var gold: Color { plain ? TGTheme.gold : Color(light: 0xc98a12, dark: 0xf0b94a) }
    static var goldSoft: Color { plain ? TGTheme.goldSoft : Color(light: 0xf8e8bf, dark: 0x3b301a) }
    static var bad: Color { plain ? TGTheme.bad : Theme.expired }
    static var helped: Color { plain ? TGTheme.helped : Color(light: 0xb5581a, dark: 0xf59a4a) }
    static var onBadge: Color { plain ? TGTheme.onBadge : Color(light: 0xfcf7ea, dark: 0x1a1208) }
}

extension Font {
    /// Trail's type in the look that's chosen: IM Fell for the earthworm, the system's for Classic.
    static func trail(_ size: CGFloat, _ style: Font.TextStyle = .body) -> Font {
        TrailTheme.plain ? .system(style) : .fell(size, style)
    }
    static func trailItalic(_ size: CGFloat, _ style: Font.TextStyle = .body) -> Font {
        TrailTheme.plain ? .system(style) : .fellItalic(size, style)
    }
    static func trailCaps(_ size: CGFloat, _ style: Font.TextStyle = .headline) -> Font {
        guard TrailTheme.plain else { return .fellCaps(size, style) }
        return style == .largeTitle ? TGFont.display(size: 26, relativeTo: .title) : .system(style).weight(.semibold)
    }
}

/// The forest floor behind every Trail screen: bare soil with fallen leaves around it.
struct TrailGround: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if TrailTheme.plain {
            TrailTheme.bg.ignoresSafeArea().accessibilityHidden(true)
        } else {
            painting
        }
    }

    private var painting: some View {
        GeometryReader { box in
            // the painting is tall, for a phone. On a screen that's wider than tall (the iPad) it
            // is laid on its side, so the whole of it shows and it isn't blown up to fill the width
            let sideways = box.size.width > box.size.height
            Image("TrailGround")
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: sideways ? box.size.height : box.size.width, height: sideways ? box.size.width : box.size.height)
                .rotationEffect(.degrees(sideways ? 90 : 0))
                .frame(width: box.size.width, height: box.size.height)
                .clipped()
        }
        .overlay(Color.black.opacity(scheme == .dark ? 0.45 : 0))
        .overlay(alignment: .top) {
            // a fade behind the clock and battery, so they read over the leaves
            LinearGradient(stops: [.init(color: TrailTheme.bg.opacity(0.92), location: 0.45), .init(color: TrailTheme.bg.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 78)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

// MARK: - The worm

/// The painted earthworm, sliced crosswise so it can be laid along any path. The painting is
/// straightened to one even thickness (the tapering ends are put back while drawing), head at the right.
@MainActor
enum TrailWormArt {
    /// Points of worm, in body widths, that each slice covers.
    private static let step: CGFloat = 0.1
    /// Body widths kept as they are at the head (with its pale saddle) and at the tail.
    private static let headPart: CGFloat = 4.6, tailPart: CGFloat = 3

    /// Decoded into small bitmaps of their own: cut straight from the asset, every slice would
    /// unpack the whole painting again the first time it's drawn, and the first stroke would stall.
    private static let slices: [Image] = {
        guard let strip = UIImage(named: "TrailWorm")?.cgImage else { return [] }
        let h = CGFloat(strip.height), all = CGFloat(strip.width), long = (step * h * 1.7).rounded()
        func bitmap(_ width: CGFloat, _ draw: (CGContext) -> Void) -> CGImage? {
            guard let c = CGContext(data: nil, width: Int(width), height: strip.height, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            draw(c)
            return c.makeImage()
        }
        guard let whole = bitmap(all, { $0.draw(strip, in: CGRect(x: 0, y: 0, width: all, height: h)) }) else { return [] }
        return (0..<Int(all / h / step)).compactMap { k in
            // a little wider than its step, so neighbours overlap round a bend
            let x = min((CGFloat(k) * step * h).rounded(), all - long)
            return bitmap(long) { $0.draw(whole, in: CGRect(x: -x, y: 0, width: all, height: h)) }.map { Image(decorative: $0, scale: 1) }
        }
    }()

    /// Gets the slices ready before the first touch.
    static func warm() { _ = slices }

    /// How thick the worm is, `d` body widths from an end that tapers over `over` widths.
    private static func taper(_ d: CGFloat, over: CGFloat, tip: CGFloat) -> CGFloat {
        guard d < over else { return 1 }
        let t = max(0, d / over)
        let slope = tip + (1 - tip) * sin(t * .pi / 2)
        let round = min(1, d / 0.35)
        return slope * sqrt(max(0, 1 - (1 - round) * (1 - round)))
    }

    /// Draws the worm along `line` from its tail (at 0) to its head (at `length`), `width` thick.
    static func draw(in context: inout GraphicsContext, line: TrailLine, length: CGFloat, width: CGFloat) {
        guard !slices.isEmpty, length > 0, width > 0 else { return }
        var shade = context
        shade.addFilter(.blur(radius: width * 0.12))
        shade.translateBy(x: width * 0.05, y: width * 0.12)
        shade.stroke(line.path(from: width * 0.3, to: length - width * 0.3), with: .color(.black.opacity(0.4)),
                     style: StrokeStyle(lineWidth: width * 0.9, lineCap: .round, lineJoin: .round))

        var resolved: [Int: GraphicsContext.ResolvedImage] = [:]
        let total = length / width, all = CGFloat(slices.count) * step
        // a short worm is the whole painting made smaller at both ends; a long one repeats its middle
        let k = min(1, total / (headPart + tailPart))
        let head = headPart * k, tail = tailPart * k, middle = all - headPart - tailPart
        var d: CGFloat = 0
        while d < total {
            let toHead = total - d
            let u: CGFloat
            if d < tail { u = d / k } else if toHead <= head { u = all - toHead / k } else {
                // there and back again, so the rings never jump
                let m = (toHead - head).truncatingRemainder(dividingBy: middle * 2)
                u = all - headPart - (m < middle ? m : middle * 2 - m)
            }
            let n = max(0, min(slices.count - 1, Int(u / step)))
            let slice = resolved[n] ?? context.resolve(slices[n])
            resolved[n] = slice
            let thick = width * min(taper(d, over: min(1.8, total * 0.45), tip: 0.3), taper(toHead, over: min(1, total * 0.4), tip: 0.68))
            let at = line.point(at: d * width)
            var c = context
            c.translateBy(x: at.point.x, y: at.point.y)
            c.rotate(by: .radians(at.angle))
            let long = width * step * 1.7
            c.draw(slice, in: CGRect(x: -long / 2, y: -thick / 2, width: long, height: thick))
            d += step
        }
    }
}

/// A smooth line through the squares of a trail, measured along its length.
struct TrailLine {
    private var points: [CGPoint] = []
    private var lengths: [CGFloat] = []
    /// How far along the line the worm's head is when it rests in each square.
    private(set) var rests: [CGFloat] = []

    /// `side` is a square's size. The line enters and leaves each square at the middle of an edge and
    /// rounds the corners; the ends stop just short of the far edge, so the head and the tail show
    /// past the number they sit on.
    init(cells: [Int], columns N: Int, side: CGFloat) {
        guard let first = cells.first else { return }
        let past = side * (cells.count > 1 ? 0.48 : 0.4), behind = side * 0.4
        func center(_ c: Int) -> CGPoint { CGPoint(x: (CGFloat(c % N) + 0.5) * side, y: (CGFloat(c / N) + 0.5) * side) }
        func way(_ a: Int, _ b: Int) -> CGVector { CGVector(dx: CGFloat(b % N - a % N), dy: CGFloat(b / N - a / N)) }
        func along(_ p: CGPoint, _ v: CGVector, _ d: CGFloat) -> CGPoint { CGPoint(x: p.x + v.dx * d, y: p.y + v.dy * d) }

        var into = cells.count > 1 ? way(first, cells[1]) : CGVector(dx: 1, dy: 0)
        add(along(center(first), into, -behind))
        for (i, c) in cells.enumerated() {
            let mid = center(c), out = i + 1 < cells.count ? way(c, cells[i + 1]) : into
            let from = points.last ?? mid, start = lengths.last ?? 0
            if out == into {
                add(along(mid, out, i + 1 < cells.count ? side / 2 : past))
            } else {
                let to = along(mid, out, side / 2)
                for k in 1...10 {
                    // a quarter circle about the corner the turn goes round
                    let hub = CGPoint(x: mid.x - into.dx * side / 2 + out.dx * side / 2, y: mid.y - into.dy * side / 2 + out.dy * side / 2)
                    let a = CGFloat(k) / 10 * .pi / 2
                    add(CGPoint(x: hub.x + (from.x - hub.x) * cos(a) + (to.x - hub.x) * sin(a),
                                y: hub.y + (from.y - hub.y) * cos(a) + (to.y - hub.y) * sin(a)))
                }
            }
            rests.append(i == 0 ? behind + past : start + side / 2 + past)
            into = out
        }
    }

    private mutating func add(_ p: CGPoint) {
        if let q = points.last { lengths.append(lengths[lengths.count - 1] + hypot(p.x - q.x, p.y - q.y)) } else { lengths.append(0) }
        points.append(p)
    }

    /// How long the worm is when it has filled `count` squares (part squares while it grows).
    func length(filling count: CGFloat) -> CGFloat {
        guard let all = lengths.last, !rests.isEmpty else { return 0 }
        let n = min(max(1, count), CGFloat(rests.count)), i = Int(n), a = rests[i - 1]
        return min(all, i < rests.count ? a + (rests[i] - a) * (n - CGFloat(i)) : a)
    }

    func point(at d: CGFloat) -> (point: CGPoint, angle: CGFloat) {
        guard points.count > 1 else { return (points.first ?? .zero, 0) }
        var low = 0, high = lengths.count - 2
        while low < high {
            let mid = (low + high + 1) / 2
            if lengths[mid] <= d { low = mid } else { high = mid - 1 }
        }
        let a = points[low], b = points[low + 1], long = lengths[low + 1] - lengths[low]
        let t = long > 0 ? min(1, max(0, (d - lengths[low]) / long)) : 0
        return (CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t), atan2(b.y - a.y, b.x - a.x))
    }

    func path(from: CGFloat, to: CGFloat) -> Path {
        var p = Path()
        guard points.count > 1 else { return p }
        p.move(to: point(at: from).point)
        for (i, q) in points.enumerated() where lengths[i] > from && lengths[i] < to { p.addLine(to: q) }
        p.addLine(to: point(at: max(from, to)).point)
        return p
    }
}

// MARK: - Panels, pickers and badges, as TGWidgets has them but on paper

struct TrailPanel<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title).font(.trailCaps(22, .headline)).foregroundStyle(TrailTheme.ink).accessibilityAddTraits(.isHeader)
            }
            content
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .trailPaper(16)
    }
}

extension View {
    /// Paper lying on the ground: a panel, a hairline edge and a soft shadow.
    func trailPaper(_ corner: CGFloat, line: Color = TrailTheme.line) -> some View {
        background {
            RoundedRectangle(cornerRadius: corner, style: .continuous).fill(TrailTheme.paper)
                .shadow(color: .black.opacity(TrailTheme.plain ? 0 : 0.3), radius: 5, y: 3)
        }
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(line, lineWidth: 1))
    }
}

struct TrailHeader<Trailing: View>: View {
    @Environment(\.tgHome) private var home
    var title: String
    @ViewBuilder var trailing: Trailing

    init(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: home) {
                    Label("TarGames", systemImage: "chevron.left")
                        .font(.trail(16, .subheadline))
                        .foregroundStyle(TrailTheme.muted)
                        .frame(minHeight: 28, alignment: .leading)
                        .contentShape(Rectangle().inset(by: -8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to TarGames")
                Text(title).font(.trailCaps(34, .largeTitle)).foregroundStyle(TrailTheme.ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

struct TrailSeg<Value: Hashable>: View {
    var options: [(value: Value, label: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.label)
                        .font(.trailCaps(18, .subheadline))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(on ? TrailTheme.onAccent : TrailTheme.muted)
                        .background(on ? TrailTheme.accent : .clear, in: Capsule())
                        .contentShape(Rectangle().inset(by: -4))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(TrailTheme.bg, in: Capsule())
        .overlay(Capsule().strokeBorder(TrailTheme.line, lineWidth: 1))
    }
}

struct TrailBadge: View {
    var name: String
    var detail: String
    var earned: Bool

    var body: some View {
        HStack(spacing: 9) {
            TGMedal(ring: earned ? TrailTheme.gold : TrailTheme.line, star: TrailTheme.paper).frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).font(.trailCaps(17, .subheadline)).foregroundStyle(earned ? TrailTheme.ink : TrailTheme.muted)
                Text(detail).font(.trailItalic(15, .footnote)).foregroundStyle(TrailTheme.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(earned ? TrailTheme.goldSoft : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(earned ? TrailTheme.gold : TrailTheme.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), \(detail), \(earned ? "earned" : "not earned yet")")
    }
}
