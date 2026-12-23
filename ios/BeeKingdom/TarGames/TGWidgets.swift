import SwiftUI
import AVFoundation

// The pieces Sudoku and Trail share, matching shared/base.css and shared/core.js: panels, the
// segmented picker, award badges, the game header with its way home, toasts, confetti and sounds.

// MARK: - Panel (.panel)

struct TGPanel<Content: View>: View {
    var title: String?
    var meta: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, meta: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.meta = meta
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if title != nil || meta != nil {
                HStack(alignment: .firstTextBaseline) {
                    if let title {
                        Text(title).font(TGFont.display(.headline)).foregroundStyle(TGTheme.ink)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer(minLength: 10)
                    if let meta {
                        Text(meta).font(.caption).monospacedDigit().foregroundStyle(TGTheme.muted)
                    }
                }
            }
            content
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TGTheme.paper, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(TGTheme.line, lineWidth: 1))
    }
}

// MARK: - Segmented picker (.seg)

/// A row of choices where one is picked, like the level picker.
struct TGSeg<Value: Hashable>: View {
    var options: [(value: Value, label: String)]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.value) { option in
                let on = option.value == selection
                Button { selection = option.value } label: {
                    Text(option.label)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .foregroundStyle(on ? TGTheme.onAccent : TGTheme.muted)
                        .background(on ? TGTheme.accent : .clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(TGTheme.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(TGTheme.line, lineWidth: 1))
    }
}

// MARK: - Award badges (.badge)

/// The medal from the web games: a disc with a star cut out of it.
struct TGMedal: View {
    var ring: Color = TGTheme.gold
    var star: Color = TGTheme.paper

    var body: some View {
        Canvas { context, size in
            let s = min(size.width, size.height) / 36
            context.fill(Path(ellipseIn: CGRect(x: s, y: s, width: 34 * s, height: 34 * s)), with: .color(ring))
            let points: [(Double, Double)] = [(18, 7.5), (21.1, 14.1), (28.3, 14.9), (22.9, 19.8), (24.4, 26.9),
                                              (18, 23.3), (11.6, 26.9), (13.1, 19.8), (7.7, 14.9), (14.9, 14.1)]
            var path = Path()
            for (i, p) in points.enumerated() {
                let point = CGPoint(x: p.0 * s, y: p.1 * s)
                if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.closeSubpath()
            context.fill(path, with: .color(star))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// One award in the Awards grid: gold when earned, grey when not.
struct TGBadge: View {
    var name: String
    var detail: String
    var earned: Bool

    var body: some View {
        HStack(spacing: 9) {
            TGMedal(ring: earned ? TGTheme.gold : TGTheme.line).frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.footnote.weight(.semibold)).foregroundStyle(earned ? TGTheme.ink : TGTheme.muted)
                Text(detail).font(.caption2).foregroundStyle(TGTheme.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(earned ? TGTheme.goldSoft : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(earned ? TGTheme.gold : TGTheme.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name), \(detail), \(earned ? "earned" : "not earned yet")")
    }
}

// MARK: - Game header: the way home, then the title

/// The top of a game's screen: "‹ TarGames" back to the home screen, the title, and anything on the right.
struct TGHeader<Trailing: View>: View {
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
                        .labelStyle(.titleAndIcon)
                        .font(.caption)
                        .foregroundStyle(TGTheme.muted)
                        .frame(minHeight: 28, alignment: .bottomLeading)
                        .contentShape(Rectangle().inset(by: -8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to TarGames")
                Text(title).font(TGFont.display(size: 26, relativeTo: .title)).foregroundStyle(TGTheme.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

// MARK: - Toasts and confetti

/// Toasts ("Achievement unlocked") and the win confetti. A game puts `.tgOverlays()` on its root
/// view once, then calls `TGToasts.shared` from anywhere.
@MainActor @Observable
final class TGToasts {
    static let shared = TGToasts()

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        var title: String
        var text: String
        var medal: Bool
    }

    fileprivate(set) var toasts: [Toast] = []
    /// Counts the bursts; `confettiOn` is true only while one is in the air, so a screen that's built
    /// again later doesn't throw an old one.
    fileprivate(set) var confettiRun = 0
    fileprivate(set) var confettiOn = false

    func achievement(_ name: String) { show(Toast(title: "Achievement unlocked", text: name, medal: true), for: 3.2) }
    func notice(_ title: String, _ text: String) { show(Toast(title: title, text: text, medal: false), for: 2.6) }
    func confetti() {
        confettiRun += 1
        confettiOn = true
        let run = confettiRun
        Task {
            try? await Task.sleep(for: .seconds(2.7))
            if confettiRun == run { confettiOn = false }
        }
    }
    /// Clears any confetti still falling: the player has moved on.
    func stopConfetti() { confettiOn = false }

    private func show(_ toast: Toast, for seconds: Double) {
        toasts.append(toast)
        UIAccessibility.post(notification: .announcement, argument: "\(toast.title): \(toast.text)")
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            toasts.removeAll { $0.id == toast.id }
        }
    }
}

extension View {
    /// Shows TarGames toasts and confetti over this view.
    func tgOverlays() -> some View { modifier(TGOverlays()) }
}

private struct TGOverlays: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var model: TGToasts { .shared }

    func body(content: Content) -> some View {
        content
            .overlay {
                if model.confettiOn, !reduceMotion {
                    TGConfetti().id(model.confettiRun).allowsHitTesting(false).ignoresSafeArea()
                }
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 8) {
                    ForEach(model.toasts) { toast in
                        HStack(spacing: 10) {
                            if toast.medal { TGMedal(ring: TGTheme.gold, star: TGTheme.ink).frame(width: 30, height: 30) }
                            VStack(alignment: .leading, spacing: 0) {
                                Text(toast.title.uppercased()).font(.caption2).kerning(0.6).opacity(0.75)
                                Text(toast.text).font(TGFont.display(.callout))
                            }
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(TGTheme.paper)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: 360)
                        .background(TGTheme.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 12, y: 8)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 72)
                .animation(.spring(duration: 0.35, bounce: 0.3), value: model.toasts)
                .allowsHitTesting(false)
            }
            .onDisappear { model.stopConfetti() }
    }
}

/// 140 bits of paper thrown up from the middle of the screen, fading over 2.6 seconds.
private struct TGConfetti: View {
    private struct Bit { var x, y, vx, vy, size, turn, spin: Double; var color: Color }
    private final class Flight {
        var bits: [Bit] = []
        var steps = 0
    }

    @State private var start = Date()
    @State private var flight = Flight()
    private static let colors: [Color] = [TGTheme.accent, TGTheme.gold, TGTheme.good, TGTheme.bad, Color(hex: 0x8a5cf0)]

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let elapsed = timeline.date.timeIntervalSince(start)
                guard elapsed < 2.6 else { return }
                if flight.bits.isEmpty {
                    flight.bits = (0..<140).map { k in
                        Bit(x: size.width / 2 + Double.random(in: -0.5...0.5) * size.width * 0.3, y: size.height * 0.38,
                            vx: Double.random(in: -5.5...5.5), vy: -Double.random(in: 0...13) - 4,
                            size: 5 + Double.random(in: 0...6), turn: Double.random(in: 0...6.28),
                            spin: Double.random(in: -0.175...0.175), color: Self.colors[k % Self.colors.count])
                    }
                }
                // the web version moves each bit once a frame at 60 frames a second
                let want = Int(elapsed * 60)
                while flight.steps < want {
                    flight.steps += 1
                    for i in flight.bits.indices {
                        flight.bits[i].vy += 0.32
                        flight.bits[i].vx *= 0.99
                        flight.bits[i].x += flight.bits[i].vx
                        flight.bits[i].y += flight.bits[i].vy
                        flight.bits[i].turn += flight.bits[i].spin
                    }
                }
                context.opacity = max(0, 1 - elapsed / 2.6)
                for bit in flight.bits {
                    var c = context
                    c.translateBy(x: bit.x, y: bit.y)
                    c.rotate(by: .radians(bit.turn))
                    c.fill(Path(CGRect(x: -bit.size / 2, y: -bit.size / 3, width: bit.size, height: bit.size * 0.66)), with: .color(bit.color))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Sounds

/// The web games' three sounds, made from sine tones the same way: a rising chord for a win,
/// a low thud for a mistake, one chime (two for a double) for something good. They play as
/// ambient audio, so the ring switch silences them. Each game decides whether sound is on.
@MainActor
enum TGSound {
    case win, bad, good, goodTwice

    /// Made and started on the audio queue: starting a player on the main thread can take longer
    /// than a frame, which shows as a stutter.
    func play() {
        let sound = self
        TGAudio.queue.async { TGAudio.shared.play(sound) }
    }

    nonisolated fileprivate func wav() -> Data {
        let rate = 44100.0
        let notes: [Double], gap: Double, fade: Double, peak: Double
        switch self {
        case .win: (notes, gap, fade, peak) = ([523.25, 659.25, 783.99, 1046.5], 0.11, 0.5, 0.3)
        case .bad: (notes, gap, fade, peak) = ([196], 0.07, 0.18, 0.25)
        case .good: (notes, gap, fade, peak) = ([880], 0.07, 0.18, 0.3)
        case .goodTwice: (notes, gap, fade, peak) = ([880, 1174.66], 0.07, 0.18, 0.3)
        }
        let length = Double(notes.count - 1) * gap + fade + 0.05
        var samples = [Double](repeating: 0, count: Int(length * rate))
        for (k, hz) in notes.enumerated() {
            let from = Int(Double(k) * gap * rate)
            for i in 0..<Int(fade * rate) where from + i < samples.count {
                let t = Double(i) / rate
                // a 10 ms attack, then an exponential fade, as the Web Audio version ramps its gain
                let level = t < 0.01 ? peak * t / 0.01 : peak * pow(0.0001 / peak, (t - 0.01) / (fade - 0.01))
                let phase = hz * t
                let wave = self == .bad ? 4 * abs(phase - (phase + 0.5).rounded(.down)) - 1 : sin(2 * .pi * phase)
                samples[from + i] += level * wave
            }
        }
        var data = Data()
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); put(36 + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(rate)); put(UInt32(rate) * 2); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(bytes)
        for s in samples { put(Int16(max(-1, min(1, s)) * 32767)) }
        return data
    }
}

/// Where every game's sounds are made and started, off the main thread.
final class TGAudio: @unchecked Sendable {
    static let queue = DispatchQueue(label: "targames.audio", qos: .userInteractive)
    fileprivate static let shared = TGAudio()
    // only touched on the queue
    private var players: [TGSound: AVAudioPlayer] = [:]
    private var ready = false

    /// Sets the app's audio to ambient, once. Call on the queue.
    static func prepare() {
        guard !shared.ready else { return }
        shared.ready = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
    }

    fileprivate func play(_ sound: TGSound) {
        Self.prepare()
        if players[sound] == nil { players[sound] = try? AVAudioPlayer(data: sound.wav()) }
        guard let player = players[sound] else { return }
        player.currentTime = 0
        player.play()
    }
}
