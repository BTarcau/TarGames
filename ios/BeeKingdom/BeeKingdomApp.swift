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
        }
    }
}

/// Push notifications for online games: "your turn", reminders, someone joined.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    @MainActor static var hub: OnlineHub?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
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
        let code = notification.request.content.userInfo["code"] as? String
        let finish = UncheckedDone(done)
        Task { @MainActor in
            let show = Self.hub?.notified(code: code) ?? true
            finish.call(show ? [.banner, .sound] : [])
        }
    }

    /// The player tapped a notification: open that game.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let code = response.notification.request.content.userInfo["code"] as? String
        let finish = UncheckedDone(done)
        Task { @MainActor in
            if let code, let hub = Self.hub {
                hub.open(code: code)
                Task { await hub.refresh() }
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
    var body: some View {
        TabView {
            Tab("Play", systemImage: "hexagon") { PlayScreen() }
            Tab("Cards", systemImage: "leaf") { CardsScreen() }
            Tab("Awards", systemImage: "medal") { AwardsScreen() }
        }
        .tint(Theme.accent)
    }
}
