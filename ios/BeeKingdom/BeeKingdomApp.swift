import SwiftUI
import UIKit

@main
struct BeeKingdomApp: App {
    @State private var data: GameData
    @State private var online: OnlineHub

    init() {
        let data = GameData()
        _data = State(initialValue: data)
        _online = State(initialValue: OnlineHub(cards: data.cards))
        Fell.register()
        // screen titles in IM Fell small caps, in the ink color
        let ink = UIColor(Theme.ink)
        let bar = UINavigationBar.appearance()
        if let large = UIFont(name: Fell.smallCaps, size: 36) {
            bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large), .foregroundColor: ink]
        }
        if let small = UIFont(name: Fell.smallCaps, size: 20) {
            bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: small), .foregroundColor: ink]
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(data)
                .environment(online)
                .task { await online.start() }
        }
    }
}

/// The three tabs, as in the web version: Play, Cards and Awards.
struct RootView: View {
    var body: some View {
        TabView {
            Tab("Play", systemImage: "hexagon") { PlayScreen() }
            Tab("Cards", systemImage: "leaf") { CardsScreen() }
            Tab("Awards", systemImage: "medal") { AwardsScreen() }
        }
        .tint(Theme.accent)
    }
}
