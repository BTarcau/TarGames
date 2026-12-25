import AVFoundation
import UIKit

// Brick Smash's sounds, made from tones when first needed (no sound files), and its haptics.
// They play as ambient audio, so the ring switch silences them. The brick, crack and paddle
// sounds and the pick-up jingle are played in the voice of the ball in play (SmashBallVoice).

@MainActor
enum SmashSound {
    enum Kind: Hashable {
        case paddle, rubber, wall, brick(Int), crack, steel, boom, good, bad, loop, lost, launch, cleared, portal
        case rocket, rocketBoom, magnet, cannon
        /// Catching bonus points (higher for bigger values), and a mystery capsule opening.
        case coin(Int), mystery
        /// A material brick hit, and breaking; a fuse burning; a ghost going to static.
        case chip(SmashBrickKind), rubble(SmashBrickKind), fizz, tvStatic
        /// A prism; loose bricks falling; a crate or countdown opening; the wall sinking a row.
        case prism, fall, opened, sink
    }

    fileprivate struct Key: Hashable, Sendable { var kind: Kind; var voice: SmashBallVoice }
    private static var last: [Key: Double] = [:]
    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private static let notice = UINotificationFeedbackGenerator()

    /// Whether a sound takes the ball's voice.
    private static func voiced(_ kind: Kind) -> Bool {
        switch kind {
        case .paddle, .brick, .crack, .good: true
        default: false
        }
    }

    private static func key(_ kind: Kind, _ voice: SmashBallVoice) -> Key {
        Key(kind: kind, voice: voiced(kind) ? voice : SmashBallVoice())
    }

    static func play(_ kind: Kind, on: Bool, voice: SmashBallVoice = SmashBallVoice()) {
        guard on else { return }
        // the same sound at most every 35 ms, so a blast of bricks doesn't roar
        let key = key(kind, voice)
        let now = CACurrentMediaTime()
        if let t = last[key], now - t < 0.035 { return }
        last[key] = now
        SmashAudio.shared.play(key)
    }

    /// Makes the sounds a board is sure to need before the first hit, in the ball's voice.
    static func warm(voice: SmashBallVoice = SmashBallVoice()) {
        let kinds: [Kind] = [.launch, .paddle, .wall, .crack, .steel, .lost] + (0..<8).map { .brick($0) }
        SmashAudio.shared.warm(kinds.map { key($0, voice) })
    }

    static func buzz(_ kind: Kind) {
        switch kind {
        case .paddle: light.impactOccurred(intensity: 0.5)
        case .boom, .rocketBoom: heavy.impactOccurred()
        case .rocket: light.impactOccurred(intensity: 0.7)
        case .lost: notice.notificationOccurred(.error)
        case .cleared: notice.notificationOccurred(.success)
        case .good, .loop: light.impactOccurred()
        default: break
        }
    }

    // MARK: Making the tones

    nonisolated fileprivate static func wav(_ kind: Kind, voice v: SmashBallVoice) -> Data {
        let rate = 44100.0
        var samples: [Double]
        var noise = SmashRandom(seed: 11)
        func tone(_ hz: Double, to end: Double? = nil, length: Double, peak: Double, square: Bool = false, at start: Double = 0, into out: inout [Double]) {
            let n = Int(length * rate), from = Int(start * rate)
            if out.count < from + n { out += Array(repeating: 0, count: from + n - out.count) }
            var phase = 0.0
            for i in 0..<n {
                let t = Double(i) / rate
                let f = end.map { hz + ($0 - hz) * t / length } ?? hz
                phase += f / rate
                let level = (t < 0.004 ? t / 0.004 : 1) * pow(0.001, t / length) * peak
                let p = phase.truncatingRemainder(dividingBy: 1)
                let wave = square ? (p < 0.5 ? 1.0 : -1.0) * 0.5 : sin(2 * .pi * phase)
                out[from + i] += level * wave
            }
        }
        /// A note in the ball's voice.
        func voiced(_ hz: Double, length: Double, peak: Double, at start: Double = 0, into out: inout [Double]) {
            let len = length * v.length, f0 = hz * v.pitch, f1 = f0 * v.bend
            let n = Int(len * rate), from = Int(start * rate)
            if out.count < from + n { out += Array(repeating: 0, count: from + n - out.count) }
            var phase = 0.0
            for i in 0..<n {
                let t = Double(i) / rate
                phase += (f0 + (f1 - f0) * t / len) / rate
                let level = (t < 0.004 ? t / 0.004 : 1) * pow(0.001, t / len) * peak
                let p = phase.truncatingRemainder(dividingBy: 1)
                var wave: Double
                switch v.wave {
                case .square: wave = (p < 0.5 ? 1.0 : -1.0) * 0.5
                case .sine: wave = sin(2 * .pi * phase)
                case .saw: wave = (2 * p - 1) * 0.6
                case .triangle: wave = 4 * abs(p - 0.5) - 1
                }
                if v.crackle > 0 { wave = wave * (1 - v.crackle) + (noise.unit() * 2 - 1) * v.crackle * (noise.chance(0.3) ? 1 : 0.2) }
                out[from + i] += level * wave
            }
        }
        /// Noise, smoothed by `soft` (0: hiss … 0.95: a dull rumble), dying away over `length`.
        func hiss(length: Double, peak: Double, soft: Double = 0, at start: Double = 0, grit: Double = 1, into out: inout [Double]) {
            let n = Int(length * rate), from = Int(start * rate)
            if out.count < from + n { out += Array(repeating: 0, count: from + n - out.count) }
            var last = 0.0
            for i in 0..<n {
                let t = Double(i) / rate
                let raw = (noise.unit() * 2 - 1) * (noise.chance(grit) ? 1 : 0.15)
                last = last * soft + raw * (1 - soft)
                let level = (t < 0.002 ? t / 0.002 : 1) * pow(0.001, t / length) * peak / max(0.25, 1 - soft)
                out[from + i] += level * last
            }
        }
        samples = []
        switch kind {
        case .chip(let m):
            switch m {
            case .sandstone:
                hiss(length: 0.07, peak: 0.22, soft: 0.6, grit: 0.4, into: &samples)
            case .ice:
                tone(2350, length: 0.08, peak: 0.13, into: &samples)
                tone(3520, length: 0.05, peak: 0.08, into: &samples)
                hiss(length: 0.03, peak: 0.08, into: &samples)
            case .stone:
                tone(150, to: 110, length: 0.07, peak: 0.3, into: &samples)
                hiss(length: 0.04, peak: 0.12, soft: 0.5, into: &samples)
            default:
                tone(1250, length: 0.05, peak: 0.16, into: &samples)
                tone(1870, length: 0.04, peak: 0.1, into: &samples)
                hiss(length: 0.02, peak: 0.08, into: &samples)
            }
        case .rubble(let m):
            switch m {
            case .sandstone:
                // a soft collapse, like a sandcastle going
                hiss(length: 0.28, peak: 0.25, soft: 0.75, grit: 0.35, into: &samples)
                tone(120, to: 70, length: 0.15, peak: 0.12, into: &samples)
            case .ice:
                // a tinkle of falling pieces
                for (k, hz) in [2640.0, 3960, 3130, 4700, 2960].enumerated() {
                    tone(hz, length: 0.12, peak: 0.1, at: Double(k) * 0.035, into: &samples)
                }
                hiss(length: 0.06, peak: 0.12, into: &samples)
            case .stone:
                hiss(length: 0.3, peak: 0.3, soft: 0.85, into: &samples)
                tone(95, to: 50, length: 0.25, peak: 0.3, into: &samples)
            default:
                // a sharp crack, then a ring
                hiss(length: 0.04, peak: 0.2, into: &samples)
                tone(1400, length: 0.05, peak: 0.16, into: &samples)
                tone(720, length: 0.3, peak: 0.12, at: 0.02, into: &samples)
                tone(1080, length: 0.22, peak: 0.06, at: 0.02, into: &samples)
            }
        case .fizz:
            // a quick sizzle that pops
            hiss(length: 0.13, peak: 0.14, soft: 0.15, grit: 0.6, into: &samples)
            tone(600, to: 1500, length: 0.1, peak: 0.06, into: &samples)
        case .tvStatic:
            // a burst of snow with a mains hum under it, cut off with a click
            hiss(length: 0.3, peak: 0.18, into: &samples)
            tone(60, length: 0.3, peak: 0.12, square: true, into: &samples)
            tone(15700, length: 0.25, peak: 0.02, into: &samples)
        case .prism:
            // a glassy run up
            for (k, hz) in [1046.5, 1318.5, 1568, 2093, 2637].enumerated() {
                tone(hz, length: 0.16, peak: 0.12, at: Double(k) * 0.03, into: &samples)
            }
        case .fall:
            // a whistle down, then a soft tumble
            tone(1100, to: 260, length: 0.3, peak: 0.14, into: &samples)
            hiss(length: 0.12, peak: 0.12, soft: 0.8, into: &samples)
        case .opened:
            tone(420, length: 0.04, peak: 0.16, square: true, into: &samples)
            tone(840, length: 0.08, peak: 0.14, at: 0.04, into: &samples)
        case .sink: tone(130, to: 85, length: 0.22, peak: 0.28, into: &samples)
        case .paddle: voiced(392, length: 0.07, peak: 0.25, into: &samples)
        case .rubber:
            // a soft rubbery "thwock": a low thump that bends up, with a little fizz of spin
            tone(170, to: 320, length: 0.09, peak: 0.3, into: &samples)
            tone(900, to: 1500, length: 0.05, peak: 0.06, at: 0.01, into: &samples)
        case .wall: tone(260, length: 0.04, peak: 0.12, square: true, into: &samples)
        case .brick(let row):
            let notes = [1046.5, 932.3, 784, 698.5, 622.3, 523.3, 466.2, 392]
            voiced(notes[((row % 8) + 8) % 8], length: 0.09, peak: 0.22, into: &samples)
        case .crack: voiced(330, length: 0.06, peak: 0.2, into: &samples)
        case .steel:
            tone(1600, length: 0.08, peak: 0.12, into: &samples)
            tone(2400, length: 0.06, peak: 0.08, into: &samples)
        case .boom:
            var rng = SmashRandom(seed: 7)
            let n = Int(0.35 * rate)
            samples = (0..<n).map { i in
                let t = Double(i) / rate
                return (rng.unit() * 2 - 1) * 0.45 * pow(0.002, t / 0.35)
            }
            tone(90, to: 40, length: 0.3, peak: 0.4, into: &samples)
        case .good:
            voiced(660, length: 0.08, peak: 0.2, into: &samples)
            voiced(990, length: 0.12, peak: 0.2, at: 0.07, into: &samples)
            voiced(1320, length: 0.14, peak: 0.16, at: 0.14, into: &samples)
        case .bad:
            tone(440, length: 0.1, peak: 0.2, square: true, into: &samples)
            tone(294, length: 0.14, peak: 0.2, square: true, at: 0.09, into: &samples)
        case .loop: tone(300, to: 1400, length: 0.4, peak: 0.2, into: &samples)
        case .lost: tone(440, to: 110, length: 0.45, peak: 0.25, square: true, into: &samples)
        case .launch: tone(523, to: 784, length: 0.08, peak: 0.15, into: &samples)
        case .portal: tone(1200, to: 400, length: 0.18, peak: 0.15, into: &samples)
        case .rocket:
            // a rising whoosh: hiss that swells, over a tone sweeping up
            var rng = SmashRandom(seed: 21)
            let n = Int(0.22 * rate)
            samples = (0..<n).map { i in
                let t = Double(i) / rate
                return (rng.unit() * 2 - 1) * 0.16 * sin(.pi * t / 0.22)
            }
            tone(220, to: 880, length: 0.2, peak: 0.12, into: &samples)
        case .rocketBoom:
            // a short, sharp bang: higher and quicker than TNT
            var rng = SmashRandom(seed: 23)
            let n = Int(0.22 * rate)
            samples = (0..<n).map { i in
                let t = Double(i) / rate
                return (rng.unit() * 2 - 1) * 0.4 * pow(0.002, t / 0.22)
            }
            tone(160, to: 60, length: 0.18, peak: 0.35, into: &samples)
        case .magnet:
            // a soft electric hum that wobbles
            let n = Int(0.18 * rate)
            samples = (0..<n).map { i in
                let t = Double(i) / rate
                let level = min(1, t / 0.03) * min(1, (0.18 - t) / 0.06) * 0.14
                return level * (sin(2 * .pi * 120 * t) + 0.5 * sin(2 * .pi * 240 * t + 3 * sin(2 * .pi * 18 * t)))
            }
        case .cannon:
            // a little pop-pop, one per gun
            tone(700, to: 300, length: 0.04, peak: 0.13, square: true, into: &samples)
            tone(650, to: 280, length: 0.04, peak: 0.11, square: true, at: 0.03, into: &samples)
        case .coin(let n):
            // a bright two-note "ding-ding", a step higher for each bigger value
            let step = n >= 500 ? 3.0 : n >= 250 ? 2.0 : n >= 100 ? 1.0 : 0.0
            let f = 988 * pow(2, step * 2 / 12)
            tone(f, length: 0.06, peak: 0.16, square: true, into: &samples)
            tone(f * 4 / 3, length: 0.22, peak: 0.16, square: true, at: 0.05, into: &samples)
            if n >= 500 { tone(f * 2, length: 0.25, peak: 0.08, at: 0.12, into: &samples) }
        case .mystery:
            // a quick wobbling run up, like a box being shaken open
            for k in 0..<6 {
                let hz = [523.25, 698.5, 587.3, 784.0, 659.25, 1046.5][k]
                tone(hz, length: 0.07, peak: 0.13, square: k % 2 == 0, at: Double(k) * 0.035, into: &samples)
            }
        case .cleared:
            for (k, hz) in [523.25, 659.25, 783.99, 1046.5].enumerated() {
                tone(hz, length: 0.4, peak: 0.25, at: Double(k) * 0.1, into: &samples)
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

/// Makes and starts the sounds on a queue of their own. Starting an AVAudioPlayer can take longer
/// than a frame, so on the main thread every bounce made the picture stutter.
private final class SmashAudio: @unchecked Sendable {
    static let shared = SmashAudio()
    private let queue = TGAudio.queue
    // only touched on the queue
    private var pools: [SmashSound.Key: [AVAudioPlayer]] = [:]
    private var turn: [SmashSound.Key: Int] = [:]

    private func pool(_ key: SmashSound.Key) -> [AVAudioPlayer] {
        TGAudio.prepare()
        if let pool = pools[key] { return pool }
        let data = SmashSound.wav(key.kind, voice: key.voice)
        let pool = (0..<3).compactMap { _ in try? AVAudioPlayer(data: data) }
        pool.forEach { $0.prepareToPlay() }
        pools[key] = pool
        return pool
    }

    func play(_ key: SmashSound.Key) {
        queue.async { [self] in
            let pool = pool(key)
            guard !pool.isEmpty else { return }
            let k = (turn[key] ?? 0) % pool.count
            turn[key] = k + 1
            pool[k].currentTime = 0
            pool[k].play()
        }
    }

    func warm(_ keys: [SmashSound.Key]) {
        queue.async { [self] in keys.forEach { _ = pool($0) } }
    }
}
