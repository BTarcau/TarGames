import SwiftUI

/// A bold line in the player's hive color just inside the edge of the screen, following its
/// rounded corners, with a strong glow inward: whose phone this is (or, passing one phone, who's
/// holding it) at a glance.
struct PlayerFrame: View {
    let color: Color

    var body: some View {
        GeometryReader { _ in
            let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .inset(by: Self.inset)
            shape
                .strokeBorder(color, lineWidth: 4)
                .shadow(color: color.opacity(0.6), radius: 5)
                .shadow(color: color.opacity(0.7), radius: 14)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// How far in from the edge of the glass the line sits.
    private static let inset: CGFloat = 3

    /// The screen's own corner rounding, from the kind of device: iPhones and iPads without a
    /// Home button have rounded screens, and older ones square corners. Apple doesn't publish the
    /// radius (55 to 62 points on recent iPhones), so this takes the roundest: a line rounder than
    /// the glass stays on screen, where a squarer one would be cut off at the corners.
    static var cornerRadius: CGFloat {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.keyWindow
        guard (window?.safeAreaInsets.bottom ?? 0) > 0 else { return 0 }
        return UIDevice.current.userInterfaceIdiom == .pad ? 18 : 62
    }
}
