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
    /// The drops and grains grow with the reader's text size, as far as seven still fit in a row.
    @ScaledMetric(relativeTo: .body) private var pip: CGFloat = 17

    var body: some View {
        // The pips fill or empty one at a time with the count.
        Counting(value: amount) { n, changing in
            HStack(spacing: 4) {
                ForEach(0..<max, id: \.self) { i in
                    ResourcePip(resource: resource, filled: i < n, size: min(pip, 28))
                        .scaleEffect(i < n ? 1 : 0.85)
                }
                Text("\(n)")
                    .contentTransition(.numericText(value: Double(n)))
                    .font(.custom(Fell.smallCaps, size: 17, relativeTo: .body))
                    .monospacedDigit()
                    .foregroundStyle(Theme.ink)
                    .frame(minWidth: 16)
                    .scaleEffect(changing ? 2.1 : 1, anchor: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(amount) \(resource == .nectar ? "Nectar" : "Pollen") of \(max)")
    }
}

/// One place in a Nectar or Pollen store: a drop or a grain, filled when it's held. The shape
/// says which store it is, so the two aren't told apart by color alone.
struct ResourcePip: View {
    let resource: Resource
    let filled: Bool
    var size: CGFloat = 15
    var empty = Theme.panel

    var body: some View {
        let shape = resource == .nectar ? AnyShape(NectarDrop()) : AnyShape(PollenGrain())
        let color = resource == .nectar ? Theme.Card.nectarBottom : Theme.Card.pollenBottom
        shape.fill(filled ? color : empty)
            // An empty place keeps the store's color in its outline, so an empty store still
            // reads as Nectar or Pollen.
            .overlay(shape.stroke(color.opacity(filled ? 1 : 0.6), lineWidth: 1.2))
            .frame(width: size, height: size)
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

/// "You have 5 Nectar · 2 Pollen", under a choice that pays or brings either, so what's in the
/// stores is in sight while picking.
struct YouHave: View {
    let player: PlayerState
    var size: CGFloat = 15

    /// Whether any of these options' words is about Nectar or Pollen.
    static func matters(_ words: [String]) -> Bool {
        words.contains { $0.localizedCaseInsensitiveContains("nectar") || $0.localizedCaseInsensitiveContains("pollen") }
    }

    var body: some View {
        HStack(spacing: 5) {
            Text("You have").font(.fellItalic(size, .subheadline)).foregroundStyle(Theme.muted)
            ResourceIcon(resource: .nectar, size: size * 0.9)
            Text("\(player.nectar) Nectar").font(.fell(size, .subheadline))
            Text("·").foregroundStyle(Theme.muted)
            ResourceIcon(resource: .pollen, size: size * 0.9)
            Text("\(player.pollen) Pollen").font(.fell(size, .subheadline))
        }
        .foregroundStyle(Theme.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("You have \(player.nectar) Nectar and \(player.pollen) Pollen")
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
    /// Rounded corners instead of a pill, for buttons that may run to more than one line.
    var corner: CGFloat? = nil
    var fontSize: CGFloat = 18

    func makeBody(configuration: Configuration) -> some View {
        PaperButtonBody(configuration: configuration, kind: kind, corner: corner, fontSize: fontSize)
    }

    private struct PaperButtonBody: View {
        let configuration: Configuration
        let kind: Kind
        let corner: CGFloat?
        let fontSize: CGFloat
        @Environment(\.isEnabled) private var enabled

        private var shape: AnyShape {
            if let corner { AnyShape(RoundedRectangle(cornerRadius: corner, style: .continuous)) } else { AnyShape(Capsule()) }
        }

        var body: some View {
            configuration.label
                .font(.custom(Fell.smallCaps, size: fontSize, relativeTo: .headline))
                .multilineTextAlignment(.center)
                .padding(.horizontal, corner == nil ? 14 : 8)
                .frame(minHeight: 46)
                .foregroundStyle(kind == .primary ? Theme.onAccent : Theme.ink)
                .background {
                    switch kind {
                    case .primary: shape.fill(Theme.accent)
                    case .honey: shape.fill(Theme.honey)
                    case .outline: shape.stroke(Theme.ink.opacity(0.6), lineWidth: 1.2)
                    case .quiet: shape.fill(Theme.panel)
                    }
                }
                .contentShape(shape)
                .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
        }
    }
}

/// The app's close button (`CloseButton`, in ChoosingAids.swift) under the name the game's
/// sheets were first given. (A sheet with a navigation bar has Cancel or Done in the bar instead.)
struct PaperCloseButton: View {
    var hint: String? = nil
    let action: () -> Void

    var body: some View { CloseButton(hint: hint, action: action) }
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

/// A wasp seen from above: narrow wings, a waisted body and a pointed, banded tail, drawn on a
/// 16-unit square to sit beside `BeeGlyph`.
struct WaspGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = size.width / 16
            func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: x * s, y: y * s, width: w * s, height: h * s) }
            let ink = Color(red: 0.16, green: 0.12, blue: 0.06)
            // Long, narrow wings swept back.
            var left = Path(); left.addEllipse(in: r(1.2, 4.2, 6.2, 2.6))
            var right = Path(); right.addEllipse(in: r(8.6, 4.2, 6.2, 2.6))
            ctx.fill(left.applying(.init(rotationAngle: 0.25).concatenating(.init(translationX: 1.4 * s, y: -1.2 * s))), with: .color(.white.opacity(0.75)))
            ctx.fill(right.applying(.init(rotationAngle: -0.25).concatenating(.init(translationX: -2.4 * s, y: 2.8 * s))), with: .color(.white.opacity(0.75)))
            // Head and thorax, a thin waist, then the tail.
            ctx.fill(Path(ellipseIn: r(6.4, 1.2, 3.2, 2.6)), with: .color(ink))
            ctx.fill(Path(ellipseIn: r(6.0, 3.4, 4.0, 3.6)), with: .color(ink))
            var tail = Path()
            tail.move(to: CGPoint(x: 8 * s, y: 6.6 * s))
            tail.addCurve(to: CGPoint(x: 8 * s, y: 15.2 * s), control1: CGPoint(x: 12.2 * s, y: 7.2 * s), control2: CGPoint(x: 10.2 * s, y: 13 * s))
            tail.addCurve(to: CGPoint(x: 8 * s, y: 6.6 * s), control1: CGPoint(x: 5.8 * s, y: 13 * s), control2: CGPoint(x: 3.8 * s, y: 7.2 * s))
            ctx.fill(tail, with: .color(Color(hex: 0xf3d24a)))
            ctx.clip(to: tail)
            for y in [8.6, 10.8, 12.9] { ctx.fill(Path(r(4, y, 8, 1.1)), with: .color(ink)) }
        }
        .accessibilityHidden(true)
    }
}

/// The Paper Nest's wasp token, in the nest's color, drawn to match `BeeToken`.
struct WaspToken: View {
    var size: CGFloat = 20
    var body: some View {
        ZStack {
            Circle().fill(Theme.wasp)
            Circle().strokeBorder(Color(hex: 0x3a2a08), lineWidth: max(1, size * 0.08))
            WaspGlyph().padding(size * 0.12)
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.3), radius: 1, y: 0.5)
        .accessibilityHidden(true)
    }
}

/// A seat's token: a bee in the hive's color, or a wasp for the Paper Nest.
struct HiveToken: View {
    let session: GameSession
    let seat: Int
    var size: CGFloat = 20
    var body: some View {
        if session.isNest(seat) {
            WaspToken(size: size)
        } else {
            BeeToken(color: session.color(seat), size: size)
        }
    }
}

/// A confirmation in the game's own look: a paper card over the dimmed table, in place of the
/// system's grey dialog.
struct PaperConfirm: ViewModifier {
    @Binding var isPresented: Bool
    let title: String
    let message: String
    let confirmLabel: String
    let cancelLabel: String
    let onConfirm: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay {
            ZStack {
                if isPresented {
                    Color.black.opacity(0.35)
                        .ignoresSafeArea()
                        .onTapGesture { close() }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                    card
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.92).combined(with: .opacity))
                }
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.3), value: isPresented)
        }
    }

    private var card: some View {
        VStack(spacing: 14) {
            HStack(spacing: 6) {
                Hexagon().fill(Theme.honey).frame(width: 14, height: 16)
                Text(title).font(.fellCaps(24, .title2)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                Hexagon().fill(Theme.honey).frame(width: 14, height: 16)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Text(message)
                .font(.fell(18))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                Button {
                    // Before closing: closing clears the binding, which can hold what the action needs.
                    onConfirm()
                    close()
                } label: { Text(confirmLabel).frame(maxWidth: .infinity) }
                .buttonStyle(PaperButtonStyle(kind: .primary))
                Button { close() } label: { Text(cancelLabel).frame(maxWidth: .infinity) }
                    .buttonStyle(PaperButtonStyle(kind: .outline))
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(maxWidth: 340)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.Card.honeyLine.opacity(0.6), lineWidth: 1.5))
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
        .padding(.horizontal, 24)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
    }

    private func close() { isPresented = false }
}

extension View {
    /// `PaperConfirm`: ask before a move, in the game's look.
    func paperConfirm(_ title: String, isPresented: Binding<Bool>, message: String,
                      confirm: String, cancel: String = "Keep playing", onConfirm: @escaping () -> Void) -> some View {
        modifier(PaperConfirm(isPresented: isPresented, title: title, message: message,
                              confirmLabel: confirm, cancelLabel: cancel, onConfirm: onConfirm))
    }
}

/// Shows a number that steps to a new value instead of jumping: when `value` changes, the number
/// swells, counts up or down one at a time (so a steal of 2 Pollen reads 3, 2, 1), then settles.
/// A change made while the number is scrolled out of sight (the meadows are in view while a bee
/// flies) waits to count until it's back on screen.
/// `content` draws the number as it is shown, and whether it's in the middle of changing.
struct Counting<Content: View>: View {
    let value: Int
    @ViewBuilder let content: (_ shown: Int, _ changing: Bool) -> Content
    @State private var shown: Int?
    @State private var changing = false
    @State private var run = 0
    @State private var onScreen = true
    /// A change seen while off screen: the number to count from.
    @State private var waitingFrom: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        content(shown ?? value, changing)
            .onScrollVisibilityChange(threshold: 0.6) { visible in
                onScreen = visible
                if visible, let from = waitingFrom {
                    waitingFrom = nil
                    count(from: from)
                }
            }
            .onChange(of: value) { old, _ in
                run += 1
                guard !reduceMotion else { shown = nil; changing = false; waitingFrom = nil; return }
                // A change while still counting carries on from the number on screen.
                let from = waitingFrom ?? shown ?? old
                shown = from
                if onScreen { waitingFrom = nil; count(from: from) } else { waitingFrom = from }
            }
    }

    private func count(from: Int) {
        let mine = run
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(0.15))
            guard mine == run else { return }
            withAnimation(.spring(duration: 0.3, bounce: 0.4)) { changing = true }
            try? await Task.sleep(for: .seconds(0.3))
            let new = value
            let steps = abs(new - from)
            let each = steps > 0 ? min(0.25, 1.2 / Double(steps)) : 0
            var n = from
            while n != new {
                guard mine == run else { return }
                n += new > n ? 1 : -1
                withAnimation(.snappy(duration: 0.15)) { shown = n }
                try? await Task.sleep(for: .seconds(each))
            }
            // Held at full size a moment on the new number, then back down.
            try? await Task.sleep(for: .seconds(0.05))
            guard mine == run else { return }
            withAnimation(.spring(duration: 0.35)) { changing = false }
            shown = nil
        }
    }
}

/// A score or a store's amount that swells and counts to its new value (see `Counting`).
struct CountingNumber: View {
    let value: Int
    /// Which side stays put as it swells: the trailing edge for a number at the end of a row.
    var anchor: UnitPoint = .center
    var grow: CGFloat = 2.1

    var body: some View {
        Counting(value: value) { n, changing in
            Text("\(n)")
                .contentTransition(.numericText(value: Double(n)))
                .monospacedDigit()
                .scaleEffect(changing ? grow : 1, anchor: anchor)
                .zIndex(changing ? 1 : 0)
        }
        .accessibilityLabel("\(value)")
    }
}
