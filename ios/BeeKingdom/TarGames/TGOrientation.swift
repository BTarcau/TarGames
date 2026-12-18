import UIKit

/// Which ways the screen may turn. The app is portrait on iPhone; Brick Smash asks for landscape
/// while it's open and gives portrait back when it closes. (iPad is always landscape.)
@MainActor
enum TGOrientation {
    private static var phoneMask: UIInterfaceOrientationMask = .portrait

    /// What the app delegate reports.
    static var mask: UIInterfaceOrientationMask {
        UIDevice.current.userInterfaceIdiom == .pad ? .landscape : phoneMask
    }

    static func set(_ mask: UIInterfaceOrientationMask) {
        guard UIDevice.current.userInterfaceIdiom != .pad, phoneMask != mask else { return }
        phoneMask = mask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows { window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }
}
