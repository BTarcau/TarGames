import SwiftUI

/// The start screen. The game isn't playable yet (rules come in Phase 1, play in Phase 2),
/// so the buttons are shown but turned off.
struct PlayScreen: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let skep = Paintings.image("art/hives/heather.jpg") {
                        Image(uiImage: skep)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 320)
                            .mask(RadialGradient(colors: [.black, .black, .clear], center: .center, startRadius: 0, endRadius: 190))
                            .blendMode(.multiply)
                            .accessibilityHidden(true)
                    }
                    Text("Grow your hive, send bees out to the meadows, and claim the best flowers before the other hives do.")
                        .font(.custom(Fell.roman, size: 19, relativeTo: .body))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)

                    VStack(spacing: 10) {
                        BigButton(title: "New game", style: .primary)
                        HStack(spacing: 10) {
                            BigButton(title: "Join with a code", style: .outline)
                            BigButton(title: "Solo vs. wasps", style: .honey)
                        }
                        Text("The game is still being built. For now you can look through the cards and the awards.")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                            .multilineTextAlignment(.center)
                            .padding(.top, 4)
                    }
                    .padding(16)
                    .background(Theme.panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .shadow(color: .black.opacity(0.08), radius: 10, y: 6)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Theme.background)
            .navigationTitle("Bee Kingdom")
        }
    }
}

private struct BigButton: View {
    enum Style { case primary, outline, honey }
    let title: String
    let style: Style

    var body: some View {
        Button {} label: {
            Text(title)
                .font(.custom(Fell.smallCaps, size: 19, relativeTo: .headline))
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(style == .primary ? Theme.onAccent : Theme.ink)
                .background {
                    switch style {
                    case .primary: Capsule().fill(Theme.accent)
                    case .honey: Capsule().fill(Theme.honey)
                    case .outline: Capsule().strokeBorder(Theme.ink.opacity(0.7), lineWidth: 1.2)
                    }
                }
        }
        .disabled(true)
        .opacity(0.55)
    }
}
