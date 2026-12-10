import SwiftUI

/// A bold line in the player's hive color right at the edge of the screen, following its
/// rounded corners, with a strong glow inward: whose phone this is (or, passing one phone, who's
/// holding it) at a glance.
struct PlayerFrame: View {
    let color: Color

    var body: some View {
        GeometryReader { _ in
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(color, lineWidth: 4)
                .shadow(color: color.opacity(0.6), radius: 5)
                .shadow(color: color.opacity(0.7), radius: 14)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The screen's own corner rounding, so the line hugs the glass all the way round: iPhones and
    /// iPads without a Home button have rounded screens, older ones square corners. Apple doesn't
    /// publish the radius, so it goes by the screen's size in points; where two models share a
    /// size, the rounder one is taken, since a line rounder than the glass stays on screen where
    /// a squarer one would be cut off at the corners.
    static var cornerRadius: CGFloat {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.keyWindow
        guard (window?.safeAreaInsets.bottom ?? 0) > 0 else { return 0 }
        if UIDevice.current.userInterfaceIdiom == .pad { return 18 }
        let size = UIScreen.main.bounds.size
        switch (min(size.width, size.height), max(size.width, size.height)) {
        case (375, 812): return 44      // iPhone X, XS, 11 Pro, 12 mini, 13 mini
        case (414, 896): return 41.5    // iPhone XR, XS Max, 11, 11 Pro Max
        case (390, 844): return 47.33   // iPhone 12, 12 Pro, 13, 13 Pro, 14, 16e
        case (428, 926): return 53.33   // iPhone 12 Pro Max, 13 Pro Max, 14 Plus
        case (393, 852), (430, 932): return 55  // iPhone 14 Pro to 16, and their Plus / Pro Max
        default: return 62              // iPhone 16 Pro, 17 and later
        }
    }
}
