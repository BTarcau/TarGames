import AVFoundation
import SwiftUI

/// TarGames on the Apple TV: Flutterby's table, with everyone playing from their own phone or iPad.
/// Everything but this file and the icon is shared with the iPhone app (BeeKingdom/Flutterby/).
@main
struct FlutterbyTVApp: App {
    init() { Fell.register() }

    var body: some Scene {
        WindowGroup {
            FlutterbyTVScreen { flutterby, over in TVSound.play(over ? "win" : flutterby ? "flutter" : "step") }
        }
    }
}

@MainActor
private enum TVSound {
    private static var players: [String: AVAudioPlayer] = [:]

    static func play(_ name: String) {
        if players[name] == nil, let url = Bundle.main.url(forResource: name, withExtension: "wav") {
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
            players[name] = try? AVAudioPlayer(contentsOf: url)
        }
        players[name]?.currentTime = 0
        players[name]?.play()
    }
}
