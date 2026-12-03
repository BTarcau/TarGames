import SwiftUI
import BeeKingdomCore

// Small pieces shared by the game screens: bee tokens, dice, resource pips, buttons.

/// A bee seen from above: wings and a striped body, drawn on a 16-unit square.
struct BeeGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = size.width / 16
            func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * s, y: y * s, width: w * s, height: h * s) }
            ctx.fill(Path(ellipseIn: r(1.5, 2.5, 6, 4.5)), with: .color(.white.opacity(0.75)))
            ctx.fill(Path(ellipseIn: r(8.5, 2.5, 6, 4.5)), with: .color(.white.opacity(0.75)))
            ctx.fill(Path(ellipseIn: r(5, 4, 6, 10.5)), with: .color(.white))
            ctx.fill(Path(r(5, 8, 6, 1.4)), with: .color(.black.opacity(0.55)))
            ctx.fill(Path(r(5.3, 10.7, 5.4, 1.4)), with: .color(.black.opacity(0.55)))
        }
        .accessibilityHidden(true)
    }
}

/// A hive's colored bee token.
struct BeeToken: View {
    let color: Color
    var size: CGFloat = 20
    var body: some View {
        ZStack {
            Circle().fill(color)
            Circle().strokeBorder(Color(hex: 0xfcf7ea), lineWidth: max(1, size * 0.08))
            BeeGlyph().padding(size * 0.16)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
        .accessibilityHidden(true)
    }
}

/// The picture on a die face.
struct FaceIcon: View {
    let face: Face
    var size: CGFloat = 26

    var body: some View {
        Group {
            switch face {
            case .fly:
                ZStack { Circle().fill(Theme.Card.honeyLine); BeeGlyph().padding(size * 0.1) }
            case .nectar:
                NectarDrop().fill(LinearGradient(colors: [Theme.Card.nectarTop, Theme.Card.nectarBottom], startPoint: .top, endPoint: .bottom))
            case .pollen:
                PollenGrain().fill(LinearGradient(colors: [Theme.Card.pollenTop, Theme.Card.pollenBottom], startPoint: .top, endPoint: .bottom))
            case .dance:
                TrackIcon(isDance: true, size: size)
            case .buzz:
                TrackIcon(isDance: false, size: size)
            case .garden:
                Image(systemName: "camera.macro").resizable().scaledToFit().foregroundStyle(Theme.Card.buzz)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A die on the table: paper tile with its face.
struct DieView: View {
    let face: Face
    var size: CGFloat = 52
    var dim = false
    var highlighted = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
                .fill(LinearGradient(colors: [Theme.Card.paperMid, Theme.Card.paperEdge], startPoint: .top, endPoint: .bottom))
            RoundedRectangle(cornerRadius: size * 0.2, style: .continuous)
                .strokeBorder(highlighted ? Theme.accent : Theme.Card.rule, lineWidth: highlighted ? 2.5 : 1.2)
            FaceIcon(face: face, size: size * 0.58)
        }
        .frame(width: size, height: size)
        .shadow(color: Color(red: 0.24, green: 0.16, blue: 0).opacity(dim ? 0.05 : 0.22), radius: 2, y: 1.5)
        .opacity(dim ? 0.5 : 1)
    }
}

/// A row of 0–7 pips for Nectar or Pollen.
struct ResourceTrack: View {
    let resource: Resource
    let amount: Int
    let max: Int

    var body: some View {
        HStack(spacing: 4) {
            ResourceIcon(resource: resource, size: 18)
            ForEach(0..<max, id: \.self) { i in
                Circle()
                    .fill(i < amount ? (resource == .nectar ? Theme.Card.nectarBottom : Theme.Card.pollenBottom) : Theme.panel)
                    .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
                    .frame(width: 14, height: 14)
            }
            Text("\(amount)")
                .font(.custom(Fell.smallCaps, size: 17, relativeTo: .body))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 16)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(amount) \(resource == .nectar ? "Nectar" : "Pollen") of \(max)")
    }
}

struct ResourceIcon: View {
    let resource: Resource
    var size: CGFloat = 14
    var body: some View {
        Group {
            if resource == .nectar {
                NectarDrop().fill(Theme.Card.nectarBottom)
            } else {
                PollenGrain().fill(Theme.Card.pollenBottom)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A section label in small caps with an italic note on the right, like the mock-ups.
struct SectionLabel: View {
    let title: String
    var note: String = ""
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.custom(Fell.smallCaps, size: 17, relativeTo: .headline)).tracking(0.8)
            Spacer()
            Text(note).font(.custom(Fell.italic, size: 15, relativeTo: .subheadline))
        }
        .foregroundStyle(Theme.muted)
        .padding(.bottom, 3)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// The app's capsule buttons.
struct PaperButtonStyle: ButtonStyle {
    enum Kind { case primary, outline, honey, quiet }
    var kind: Kind = .outline

    func makeBody(configuration: Configuration) -> some View {
        PaperButtonBody(configuration: configuration, kind: kind)
    }

    private struct PaperButtonBody: View {
        let configuration: Configuration
        let kind: Kind
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.custom(Fell.smallCaps, size: 18, relativeTo: .headline))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)
                .frame(minHeight: 46)
                .foregroundStyle(kind == .primary ? Theme.onAccent : Theme.ink)
                .background {
                    switch kind {
                    case .primary: Capsule().fill(Theme.accent)
                    case .honey: Capsule().fill(Theme.honey)
                    case .outline: Capsule().strokeBorder(Theme.ink.opacity(0.6), lineWidth: 1.2)
                    case .quiet: Capsule().fill(Theme.panel)
                    }
                }
                .contentShape(Capsule())
                .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
        }
    }
}

extension View {
    /// The paper panel used for sections of the game screen.
    func paperPanel(padding: CGFloat = 12) -> some View {
        self.padding(padding)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.07), radius: 8, y: 4)
    }
}

/// Body text in IM Fell that grows with Dynamic Type.
extension Font {
    static func fell(_ size: CGFloat, _ style: Font.TextStyle = .body) -> Font { .custom(Fell.roman, size: size, relativeTo: style) }
    static func fellItalic(_ size: CGFloat, _ style: Font.TextStyle = .body) -> Font { .custom(Fell.italic, size: size, relativeTo: style) }
    static func fellCaps(_ size: CGFloat, _ style: Font.TextStyle = .headline) -> Font { .custom(Fell.smallCaps, size: size, relativeTo: style) }
}
