import SwiftUI
import UIKit
import CoreText

/// Bee Kingdom's paper look, matching bees/bees.css (app screens, light and dark)
/// and bees/meadow-card.css (the printed cards, which stay paper-colored in dark mode too).
enum Theme {
    // MARK: app screens (follow light / dark mode)
    static let background = Color(light: 0xfaf3e2, dark: 0x1f1a12)
    static let panel = Color(light: 0xfdf9ef, dark: 0x2a2319)
    static let ink = Color(light: 0x3a3020, dark: 0xefe4c8)
    static let muted = Color(light: 0x7a6b4c, dark: 0xb9a881)
    static let line = Color(light: 0xe2d4b2, dark: 0x3f3526)
    static let accent = Color(light: 0x6b4f8f, dark: 0xb9a0d8)
    static let onAccent = Color(light: 0xfcf7ea, dark: 0x1f1a12)
    static let honey = Color(light: 0xe9c35c, dark: 0xe0b84e)
    /// Old-print red: something that no longer holds (a watch whose meadow was claimed).
    static let expired = Color(light: 0xa8322a, dark: 0xe0786c)
    /// The Paper Nest (cards.json paperNest.color).
    static let wasp = Color(hex: 0xe8c23a)
    /// Text in the nest's color, dark enough to read on paper.
    static let waspInk = Color(light: 0x8a6a10, dark: 0xe8c23a)

    // MARK: printed cards (fixed colors, like a real card)
    enum Card {
        static let paper = Color(hex: 0xfaf3e2)
        static let paperMid = Color(hex: 0xfcf7ea)
        static let paperEdge = Color(hex: 0xf4e8cf)
        static let ink = Color(hex: 0x3a3020)
        static let soft = Color(hex: 0x7a6b4c)
        static let flavor = Color(hex: 0x5f5238)
        static let rule = Color(hex: 0xb9a67e)
        static let honey = Color(hex: 0xe9c35c)
        static let honeyLine = Color(hex: 0xa57d24)
        static let honeyInner = Color(hex: 0xf6dc8e)
        static let trackLine = Color(hex: 0x8a7245)
        static let dance = Color(hex: 0x6b4f8f)
        static let danceRing = Color(hex: 0x8d76ad)
        static let buzz = Color(hex: 0x2f7a52)
        static let buzzRing = Color(hex: 0x6aa483)
        static let nectarTop = Color(hex: 0x6ea2d2), nectarBottom = Color(hex: 0x2f5f8f)
        static let pollenTop = Color(hex: 0xf0a35c), pollenBottom = Color(hex: 0xc25e14)
    }
}

// MARK: - Fonts: IM Fell English, bundled in Fonts/ (SIL Open Font License, see Fonts/OFL.txt)

enum Fell {
    static let roman = "IM_FELL_English_Roman"
    static let italic = "IM_FELL_English_Italic"
    static let smallCaps = "IM_FELL_English_SC"

    /// Registers the bundled fonts once at launch, so nothing needs listing in Info.plist.
    static func register() {
        for file in ["IMFeENrm28P", "IMFeENit28P", "IMFeENsc28P"] {
            guard let url = Bundle.main.url(forResource: file, withExtension: "ttf") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    /// A heading that still grows with the reader's text size.
    static func title(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom(smallCaps, size: size, relativeTo: style)
    }
}

// MARK: - Which device

enum Device {
    static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    /// What to call it in a sentence: "hand the phone to…", "hand the iPad to…".
    static var name: String { isPad ? "iPad" : "phone" }
}

extension View {
    /// On a wide screen (the iPad), keeps a column of reading no wider than this, centered.
    func readingWidth(_ width: CGFloat = 640) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }
}

// MARK: - Color helpers

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }
}
