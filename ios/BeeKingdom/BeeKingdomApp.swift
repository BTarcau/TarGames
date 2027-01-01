import SwiftUI
import UIKit
import UserNotifications

@main
/// TarGames: the home screen with Sudoku, Trail and Bee Kingdom inside.
struct TarGamesApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var data: GameData
    @State private var online: OnlineHub

    init() {
        let data = GameData()
        _data = State(initialValue: data)
        let hub = OnlineHub(cards: data.cards)
        _online = State(initialValue: hub)
        AppDelegate.hub = hub
        Fell.register()
        // Bee Kingdom's screen titles in IM Fell small caps, in the ink color. Sudoku and Trail draw
        // their own headers (TGHeader) and don't show a navigation bar.
        let ink = UIColor(Theme.ink)
        let bar = UINavigationBar.appearance()
        if let large = UIFont(name: Fell.smallCaps, size: 36) {
            bar.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large), .foregroundColor: ink]
        }
        if let small = UIFont(name: Fell.smallCaps, size: 20) {
            bar.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: small), .foregroundColor: ink]
        }
        // The Play, Cards and Awards tab labels in IM Fell too. Only Bee Kingdom has a tab bar (Sudoku
        // and Trail have none, and the rules' page view shows no bar), so this reaches nothing else.
        // Font only: the selected tab keeps its tint.
        if let tab = UIFont(name: Fell.roman, size: 11) {
            let font = UIFontMetrics(forTextStyle: .caption2).scaledFont(for: tab)
            UITabBarItem.appearance().setTitleTextAttributes([.font: font], for: .normal)
            UITabBarItem.appearance().setTitleTextAttributes([.font: font], for: .selected)
        }
    }

    var body: some Scene {
        WindowGroup {
            TarGamesRoot()
                .environment(data)
                .environment(online)
                .task {
                    GameCenterSignIn.start()
                    await online.start()
                }
                // from the start, so tapping a turn notification can open the game
                .task { await FlutterbyOnline.shared.start() }
        }
    }
}

/// Push notifications from the watch server: a watch went off, someone asked to end a game.
/// (Turns and reminders come from Game Center, which opens the game through `OnlineHub`.)
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    @MainActor static var hub: OnlineHub?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    #if targetEnvironment(macCatalyst)
    /// The Mac window is set up by TGSceneDelegate.
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = TGSceneDelegate.self
        return config
    }
    #endif

    /// Portrait everywhere except Brick Smash, which turns the screen to landscape (TGOrientation).
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        MainActor.assumeIsolated { TGOrientation.mask }
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        MainActor.assumeIsolated { Self.hub?.gotDeviceToken(token) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("No push notifications: \(error.localizedDescription)")
    }

    /// With the app open: news for that game, and a banner unless it's the game on screen.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        let match = notification.request.content.userInfo["match"] as? String
        let finish = UncheckedDone(done)
        Task { @MainActor in
            let show = Self.hub?.notified(match: match) ?? true
            finish.call(show ? [.banner, .sound] : [])
        }
    }

    /// The player tapped a notification: open that game.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let match = response.notification.request.content.userInfo["match"] as? String
        let finish = UncheckedDone(done)
        Task { @MainActor in
            if let hub = Self.hub, let match {
                // Into Bee Kingdom, wherever the app was.
                UserDefaults.standard.set(TGGame.bees.rawValue, forKey: "tg-game")
                hub.open(id: match)
                if let g = hub.open { Task { await g.reload(); await g.refreshWatchServer() } }
            }
            finish.call()
        }
    }
}

/// UserNotifications' completion handlers, carried to the main actor.
private struct UncheckedDone<T>: @unchecked Sendable {
    let done: (T) -> Void
    init(_ done: @escaping (T) -> Void) { self.done = done }
    func call(_ value: T) { done(value) }
}

extension UncheckedDone where T == Void {
    init(_ done: @escaping () -> Void) { self.done = { _ in done() } }
    func call() { done(()) }
}

/// Bee Kingdom's three tabs, as in the web version: Play, Cards and Awards.
struct RootView: View {
    @State private var macTab = 0

    var body: some View {
        if TGMac.isMac {
            // On the Mac a TabView puts its tabs in the window's toolbar, which stays on top of a
            // game that's meant to fill the window. These sit in the window itself, under the game.
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    macTabButton(0, "Play", "hexagon")
                    macTabButton(1, "Cards", "leaf")
                    macTabButton(2, "Awards", "medal")
                }
                .padding(.top, 10)
                .padding(.bottom, 4)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Sections")
                switch macTab {
                case 1: CardsScreen()
                case 2: AwardsScreen()
                default: PlayScreen()
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .tint(Theme.accent)
        } else {
            TabView {
                Tab("Play", systemImage: "hexagon") { PlayScreen() }
                Tab("Cards", systemImage: "leaf") { CardsScreen() }
                Tab("Awards", systemImage: "medal") { AwardsScreen() }
            }
            .tint(Theme.accent)
        }
    }

    private func macTabButton(_ tab: Int, _ name: String, _ symbol: String) -> some View {
        let on = macTab == tab
        return Button { macTab = tab } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(name).font(.fell(18, .body))
            }
            .foregroundStyle(on ? Theme.accent : Theme.ink.opacity(0.7))
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(on ? Theme.accent.opacity(0.14) : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
    }
}
