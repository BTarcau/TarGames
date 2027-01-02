import AVFoundation
import SwiftUI

/// Bee Kingdom's sounds (made by design/make-sounds.py; the dice, step and turn are real
/// recordings by Kenney, kenney.nl, CC0; nectar's drip and pollen's shaken plant are Freesound
/// recordings by AardsReal and scholzi982, CC0, see design/make-sounds.py). They play as "ambient" audio: quiet
/// when the ring switch is on silent, and mixed with any music playing. Off with the Sound switch
/// in the game menu (`Sound.isOn`).
@MainActor
enum Sound: String, CaseIterable {
    case die, buzz, hop, step, claim, win, turn, nectar, pollen, flutter

    static let key = "beeKingdom.sound"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    func play(volume: Double = 1) {
        guard Sound.isOn else { return }
        let sound = self
        // off the main thread: starting a player there can take longer than a frame
        TGAudio.queue.async { SoundPlayers.shared.play(sound, volume: volume) }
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

/// The loaded recordings. Only touched on the audio queue.
private final class SoundPlayers: @unchecked Sendable {
    static let shared = SoundPlayers()
    /// A few players per sound, so dice knocking together can overlap.
    private var players: [Sound: [AVAudioPlayer]] = [:]
    private var next: [Sound: Int] = [:]

    private func load(_ sound: Sound) -> [AVAudioPlayer] {
        if let list = players[sound] { return list }
        TGAudio.prepare()
        // A die has six recorded clacks, so the hits of one throw don't all sound alike.
        let names = sound == .die ? (1...6).map { "die-\($0)" } : [sound.rawValue, sound.rawValue]
        let list = names.compactMap { name -> AVAudioPlayer? in
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { return nil }
            let p = try? AVAudioPlayer(contentsOf: url); p?.prepareToPlay(); return p
        }
        players[sound] = list
        return list
    }

    func play(_ sound: Sound, volume: Double) {
        let list = load(sound)
        guard !list.isEmpty else { return }
        // Dice take a clack at random (not the one just played); the others take turns.
        let k = sound == .die && list.count > 1
            ? ((next[sound] ?? 0) + Int.random(in: 1..<list.count)) % list.count
            : (next[sound] ?? 0) % list.count
        next[sound] = sound == .die ? k : k + 1
        let p = list[k]
        p.volume = Float(max(0, min(1, volume)))
        p.currentTime = 0
        p.play()
    }
}
