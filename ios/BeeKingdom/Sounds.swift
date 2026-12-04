import AVFoundation
import SwiftUI

/// Bee Kingdom's sounds (made by design/make-sounds.py). They play as "ambient" audio: quiet
/// when the ring switch is on silent, and mixed with any music playing. Off with the Sound switch
/// in the game menu (`Sound.isOn`).
@MainActor
enum Sound: String, CaseIterable {
    case die, buzz, step, claim, win, turn

    static let key = "beeKingdom.sound"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// A few players per sound, so dice knocking together can overlap.
    private static var players: [Sound: [AVAudioPlayer]] = [:]
    private static var next: [Sound: Int] = [:]
    private static var ready = false

    private static func prepare() {
        guard !ready else { return }
        ready = true
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        for sound in allCases {
            guard let url = Bundle.main.url(forResource: sound.rawValue, withExtension: "wav") else { continue }
            players[sound] = (0..<(sound == .die ? 6 : 2)).compactMap {
                _ in let p = try? AVAudioPlayer(contentsOf: url); p?.prepareToPlay(); return p
            }
        }
    }

    func play(volume: Double = 1) {
        guard Sound.isOn else { return }
        Sound.prepare()
        guard let list = Sound.players[self], !list.isEmpty else { return }
        let k = (Sound.next[self] ?? 0) % list.count
        Sound.next[self] = k + 1
        let p = list[k]
        p.volume = Float(max(0, min(1, volume)))
        p.currentTime = 0
        p.play()
    }

    /// A knock for each time a die hits the table, louder for harder hits (with the dice haptics).
    static func dice(_ impacts: [(time: Double, strength: Double)]) {
        guard isOn else { return }
        var last = -1.0
        for hit in impacts.sorted(by: { $0.time < $1.time }) where hit.time - last > 0.03 && hit.strength > 0.08 {
            last = hit.time
            DispatchQueue.main.asyncAfter(deadline: .now() + hit.time) { Sound.die.play(volume: 0.25 + 0.75 * hit.strength) }
        }
    }
}

/// The Sound switch, for a menu.
struct SoundToggle: View {
    @AppStorage(Sound.key) private var on = true
    var body: some View {
        Toggle(isOn: $on) { Label("Sound", systemImage: on ? "speaker.wave.2" : "speaker.slash") }
    }
}
